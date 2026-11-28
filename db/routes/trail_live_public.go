package routes

import (
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"net/netip"
	"strings"
	"time"

	"github.com/pocketbase/pocketbase/core"
	"github.com/pocketbase/pocketbase/tools/router"

	"pocketbase/internal/apierr"
	"pocketbase/services/live"
)

const maxPublicLiveJSONBodyBytes = 64 << 10

type maxBytesTrackingReadCloser struct {
	io.ReadCloser
	exceeded bool
}

func (r *maxBytesTrackingReadCloser) Read(p []byte) (int, error) {
	n, err := r.ReadCloser.Read(p)
	if err != nil {
		var maxBytesErr *http.MaxBytesError
		if errors.As(err, &maxBytesErr) {
			r.exceeded = true
		}
	}
	return n, err
}

func isMaxBytesError(err error) bool {
	if err == nil {
		return false
	}
	var maxBytesErr *http.MaxBytesError
	if errors.As(err, &maxBytesErr) {
		return true
	}
	var apiErr *router.ApiError
	if errors.As(err, &apiErr) {
		if rawErr, ok := apiErr.RawData().(error); ok && errors.As(rawErr, &maxBytesErr) {
			return true
		}
	}
	return false
}

type liveTrustedEdgeContextKey struct{}

func markTrustedPublicLiveRequest(r *http.Request) *http.Request {
	return r.WithContext(context.WithValue(r.Context(), liveTrustedEdgeContextKey{}, true))
}

func isTrustedPublicLiveRequest(r *http.Request) bool {
	if r == nil {
		return false
	}
	v, _ := r.Context().Value(liveTrustedEdgeContextKey{}).(bool)
	return v
}

func clientRateLimitFallbackKey(e *core.RequestEvent) string {
	if ip := strings.TrimSpace(e.RealIP()); ip != "" {
		return "ip:" + ip
	}
	if e.Request != nil {
		if host, _, err := net.SplitHostPort(e.Request.RemoteAddr); err == nil && host != "" {
			return "ip:" + host
		}
		if e.Request.RemoteAddr != "" {
			return "ip:" + e.Request.RemoteAddr
		}
	}
	return "anonymous"
}

// realClientRateLimitIPKey returns "ip:<canonical-ip>" ONLY when a real, globally
// routable client IP is known (i.e. NOT loopback, RFC1918/ULA private, link-local,
// multicast, or unspecified — such as Caddy on 127.0.0.1 or SvelteKit on a Docker
// bridge IP when TrustedProxy headers are absent). Returns "" otherwise so a shared
// proxy address can never collapse all users into a single rate-limit bucket.
func realClientRateLimitIPKey(e *core.RequestEvent) string {
	if e == nil || e.Request == nil {
		return ""
	}
	var ipStr string
	if e.App != nil {
		ipStr = strings.TrimSpace(e.RealIP())
	} else if host, _, err := net.SplitHostPort(e.Request.RemoteAddr); err == nil {
		ipStr = strings.TrimSpace(host)
	} else {
		ipStr = strings.TrimSpace(e.Request.RemoteAddr)
	}
	if ipStr == "" {
		return ""
	}
	addr, err := netip.ParseAddr(ipStr)
	if err != nil {
		return ""
	}
	addr = addr.Unmap()
	if !addr.IsValid() ||
		addr.IsLoopback() ||
		addr.IsPrivate() ||
		addr.IsLinkLocalUnicast() ||
		addr.IsLinkLocalMulticast() ||
		addr.IsMulticast() ||
		addr.IsUnspecified() {
		return ""
	}
	if addr.Is6() {
		// A single host routinely owns a whole /64; key by prefix so rotating
		// addresses inside it cannot dodge the per-IP limiter.
		return "ip:" + netip.PrefixFrom(addr, 64).Masked().String()
	}
	return "ip:" + addr.String()
}

type publicLiveEdgePolicy struct {
	optionalDevice  bool
	allowQueryToken bool
	resolveActor    bool
	allowMultipart  bool
	selectLimiter   func(set *live.LiveRateLimiterSet) *live.SlidingWindowLimiter
	// selectIPLimiter optionally adds a second, per-client-IP limiter (only when a real,
	// routable client IP is known so a shared proxy address never collapses all users).
	selectIPLimiter func(set *live.LiveRateLimiterSet) *live.SlidingWindowLimiter
	// noStore marks privacy-sensitive routes whose every response (including 429s)
	// must carry Cache-Control: no-store and X-Robots-Tag: noindex.
	noStore bool
}

func (h *TrailLiveHandler) wrapPublicLiveRoute(
	policy publicLiveEdgePolicy,
	next func(*core.RequestEvent) error,
) func(*core.RequestEvent) error {
	return func(e *core.RequestEvent) error {
		if policy.noStore {
			e.Response.Header().Set("Cache-Control", "no-store")
			e.Response.Header().Set("X-Robots-Tag", "noindex")
		}
		// 1. Strip any spoofed internal headers coming from outside!
		e.Request.Header.Del("X-Internal-Secret")
		e.Request.Header.Del("X-Device-Hash")
		e.Request.Header.Del("X-Actor-Id")

		// 1b. Enforce 64 KiB body size cap on all public live routes unless the route
		// explicitly opts into multipart/form-data uploads via policy.allowMultipart.
		var bodyTracker *maxBytesTrackingReadCloser
		isAllowedMultipart := policy.allowMultipart &&
			strings.HasPrefix(strings.ToLower(e.Request.Header.Get("Content-Type")), "multipart/form-data")
		if !isAllowedMultipart {
			if e.Request.ContentLength > maxPublicLiveJSONBodyBytes {
				return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "request_body_too_large", nil)
			}
			if e.Request.Body != nil {
				bodyTracker = &maxBytesTrackingReadCloser{
					ReadCloser: http.MaxBytesReader(e.Response, e.Request.Body, maxPublicLiveJSONBodyBytes),
				}
				e.Request.Body = bodyTracker
			}
		}

		// 2. Validate X-Device-Token (header first; compatibility fallback to ?deviceToken= on /stream).
		deviceHash, _, err := live.ResolveRequestDeviceHashWithSource(
			e.Request,
			policy.optionalDevice,
			policy.allowQueryToken,
			"",
		)
		if err != nil {
			return apierr.Write(e, http.StatusBadRequest, "bad_request", "invalid_device_token", nil)
		}
		// ?deviceToken= is accepted on /stream only (browser EventSource cannot send
		// headers); the fallback is deliberately not logged.

		// 3. Enforce sharded in-RAM sliding-window rate limiter
		if policy.selectLimiter != nil {
			limiters := h.rateLimiters()
			if lim := policy.selectLimiter(limiters); lim != nil {
				rlKey := deviceHash
				if rlKey == "" {
					rlKey = clientRateLimitFallbackKey(e)
				}
				decision := lim.Check(rlKey, h.nowUTC())
				if !decision.Allowed {
					return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "rate_limit_exceeded", time.Duration(decision.RetryAfterSec)*time.Second)
				}
			}
		}

		if policy.selectIPLimiter != nil {
			if lim := policy.selectIPLimiter(h.rateLimiters()); lim != nil {
				if ipKey := realClientRateLimitIPKey(e); ipKey != "" {
					decision := lim.Check(ipKey, h.nowUTC())
					if !decision.Allowed {
						return apierr.WriteRetry(e, http.StatusTooManyRequests, "rate_limited", "rate_limit_exceeded", time.Duration(decision.RetryAfterSec)*time.Second)
					}
				}
			}
		}

		// 4. Attach verified identity and lazily resolve ActivityPub actor ONLY where needed (/reports)
		if deviceHash != "" {
			e.Request.Header.Set("X-Device-Hash", deviceHash)
		}
		if policy.resolveActor {
			if actorID := ResolveOptionalActorID(e, h.ActorCache); actorID != "" {
				e.Request.Header.Set("X-Actor-Id", actorID)
			}
		}

		e.Request = markTrustedPublicLiveRequest(e.Request)
		err = next(e)
		if err != nil && !e.Written() && (isMaxBytesError(err) || (bodyTracker != nil && bodyTracker.exceeded)) {
			return apierr.Write(e, http.StatusRequestEntityTooLarge, "payload_too_large", "request_body_too_large", nil)
		}
		return err
	}
}

// VapidPublicKey serves GET /api/v1/live/push/vapid-public-key directly from Go.
func (h *TrailLiveHandler) VapidPublicKey(e *core.RequestEvent) error {
	disp := h.vapidDispatcher(e.App)
	pubKey, err := disp.PublicKey()
	if err != nil {
		return e.InternalServerError("Failed to initialize VAPID public key", err)
	}
	e.Response.Header().Set("Cache-Control", "public, max-age=3600")
	return e.JSON(http.StatusOK, map[string]any{
		"publicKey": pubKey,
	})
}

func (h *TrailLiveHandler) dispatchNativeSosPushIfPublic(
	app core.App,
	r *http.Request,
	dto SosAlertDto,
	pushTargets []PushTargetDto,
) bool {
	if !isTrustedPublicLiveRequest(r) {
		return false
	}
	if len(pushTargets) == 0 {
		return true
	}

	targets := make([]live.SosPushTarget, 0, len(pushTargets))
	for _, pt := range pushTargets {
		targets = append(targets, live.SosPushTarget{
			Endpoint:  pt.Endpoint,
			P256dh:    pt.P256dh,
			Auth:      pt.Auth,
			DistanceM: pt.DistanceM,
		})
	}

	disp := h.vapidDispatcher(app)
	disp.DispatchSosPushAsync(
		live.SosPushAlertInfo{
			ID:            dto.ID,
			TrailID:       dto.TrailID,
			Reason:        dto.Reason,
			Message:       dto.Message,
			RequesterName: dto.RequesterName,
		},
		targets,
		func(staleEndpoint string) {
			h.readyStore(app).DeletePushSub(staleEndpoint)
			if subRec, err := app.FindFirstRecordByData("push_subscriptions", "endpoint", staleEndpoint); err == nil && subRec != nil {
				_ = app.Delete(subRec)
			}
		},
	)
	return true
}

func registerTrailLiveRouterGroups(rtr *router.Router[*core.RequestEvent], handler *TrailLiveHandler) {
	// 1. Internal /live/* group (preserved for 100% dev compatibility with SvelteKit proxy)
	internal := rtr.Group("/live")
	internal.BindFunc(RequireLiveInternalProxy)

	internal.POST("/heartbeat", handler.Heartbeat)
	internal.DELETE("/heartbeat", handler.ClearHeartbeat)
	internal.GET("/trail/{id}/summary", handler.TrailSummary)
	internal.GET("/trail/{id}/crowd", handler.TrailCrowdHourly)
	internal.GET("/trail/{id}/leaderboard", handler.TrailLeaderboard)
	internal.GET("/trail/{id}/environment", handler.TrailEnvironment)
	internal.GET("/trail/{id}/ride-verdict", handler.GetTrailRideVerdict)
	internal.POST("/trail/{id}/ride-verdict", handler.PostTrailRideVerdict)
	internal.GET("/trail/{id}/highlights", handler.GetTrailHighlights)
	internal.POST("/trail/{id}/highlights", handler.CreateTrailHighlight)
	internal.POST("/highlights/{id}/tips", handler.CreateHighlightTip)
	internal.GET("/trail/{id}/trail-view", handler.GetTrailView)
	internal.POST("/trail/{id}/trail-view", handler.CreateTrailViewPhoto)
	internal.POST("/highlights/vote", handler.VoteHighlight)
	internal.GET("/street-preview", handler.StreetPreview)
	internal.GET("/map/ancpi-status", func(e *core.RequestEvent) error {
		if err := verifyLiveInternalSecret(e); err != nil {
			return err
		}
		return handler.Ancpi.Status(e)
	})
	internal.POST("/reports", handler.CreateReport)
	internal.POST("/reports/{id}/vote", handler.VoteReport)
	internal.POST("/sos", handler.CreateSos)
	internal.POST("/sos/relay", handler.RelaySos)
	internal.GET("/sos/mine", handler.MySos)
	internal.GET("/sos/{id}", handler.GetSosStatus)
	internal.PATCH("/sos/{id}", handler.UpdateSos)
	internal.POST("/sos/{id}/respond", handler.RespondSos)
	internal.POST("/push/subscribe", handler.PushSubscribe)
	internal.DELETE("/push/subscribe", handler.PushUnsubscribe)
	internal.POST("/push/stale", handler.ReportStalePushEndpoints)
	internal.POST("/groups", handler.CreateGroup)
	internal.GET("/groups/{code}", handler.GetGroup)
	internal.POST("/groups/{code}/join", handler.JoinGroup)
	internal.POST("/groups/{code}/ping", handler.PingGroup)
	internal.POST("/groups/{code}/leave", handler.LeaveGroup)
	internal.POST("/groups/{code}/watch", handler.CreateGroupWatch)
	internal.DELETE("/groups/{code}/watch", handler.DeleteGroupWatch)
	internal.GET("/watch/{token}", handler.GetWatch)
	internal.GET("/trips", handler.ListPlannedTrips)
	internal.POST("/trips", handler.CreatePlannedTrip)
	internal.DELETE("/trips/{id}", handler.DeletePlannedTrip)
	internal.POST("/trips/{id}/join", handler.JoinPlannedTrip)
	internal.POST("/trips/{id}/activate-group", handler.ActivatePlannedTripGroup)
	internal.GET("/stream", handler.Stream)

	// 2. Public /api/v1/live/* group (routed directly from Caddy/Nginx -> Go with zero Node.js hop)
	pub := rtr.Group("/api/v1/live")

	reqDevice := publicLiveEdgePolicy{}
	pub.POST("/heartbeat", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Heartbeat },
	}, handler.Heartbeat))
	pub.DELETE("/heartbeat", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Heartbeat },
	}, handler.ClearHeartbeat))

	pub.GET("/trail/{id}/summary", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.TrailSummary },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.TrailSummaryIP },
	}, handler.TrailSummary))
	pub.GET("/trail/{id}/crowd", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.TrailSummary },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.TrailSummaryIP },
	}, handler.TrailCrowdHourly))
	pub.GET("/trail/{id}/leaderboard", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Leaderboard },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.LeaderboardIP },
	}, handler.TrailLeaderboard))
	pub.GET("/trail/{id}/environment", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Environment },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.EnvironmentIP },
	}, handler.TrailEnvironment))
	pub.GET("/trail/{id}/ride-verdict", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.TrailSummary },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.TrailSummaryIP },
	}, handler.GetTrailRideVerdict))
	pub.POST("/trail/{id}/ride-verdict", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		resolveActor:  true,
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Votes },
	}, handler.PostTrailRideVerdict))
	pub.GET("/trail/{id}/highlights", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).Read },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).ReadIP },
	}, handler.GetTrailHighlights))
	pub.POST("/trail/{id}/highlights", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		resolveActor:  true,
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).Write },
	}, handler.CreateTrailHighlight))
	pub.POST("/highlights/{id}/tips", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		resolveActor:  true,
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).Write },
	}, handler.CreateHighlightTip))
	pub.GET("/trail/{id}/trail-view", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).Read },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).ReadIP },
	}, handler.GetTrailView))
	pub.POST("/trail/{id}/trail-view", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		resolveActor:   true,
		allowMultipart: true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).Write },
	}, handler.CreateTrailViewPhoto))
	pub.POST("/highlights/vote", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		resolveActor:  true,
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return highlightLimitersFor(s).Vote },
	}, handler.VoteHighlight))
	pub.GET("/street-preview", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		selectLimiter:   func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Environment },
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.EnvironmentIP },
	}, handler.StreetPreview))
	pub.GET("/map/ancpi-status", handler.Ancpi.Status)

	pub.POST("/reports", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		resolveActor:   true,
		allowMultipart: true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Reports },
	}, handler.CreateReport))
	pub.POST("/reports/{id}/vote", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.Votes },
	}, handler.VoteReport))

	// Rate-limiting for POST /sos is enforced inside CreateSos AFTER clientSosId de-duplication
	// so idempotent retries/replays of an existing alert never consume or trip the rate limit.
	pub.POST("/sos", handler.wrapPublicLiveRoute(reqDevice, handler.CreateSos))
	pub.POST("/sos/relay", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosRelay },
	}, handler.RelaySos))
	pub.GET("/sos/mine", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosMine },
	}, handler.MySos))
	// Read-only, PII-free status lookup (record id or clientSosId). Registered
	// after /sos/mine; the static segment always wins over the {id} wildcard.
	pub.GET("/sos/{id}", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		noStore:       true,
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosStatus },
	}, handler.GetSosStatus))
	pub.PATCH("/sos/{id}", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosUpdate },
	}, handler.UpdateSos))
	pub.POST("/sos/{id}/respond", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosRespond },
	}, handler.RespondSos))

	pub.GET("/push/vapid-public-key", handler.VapidPublicKey)
	pub.POST("/push/subscribe", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.PushSubscribe },
	}, handler.PushSubscribe))
	pub.DELETE("/push/subscribe", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.PushSubscribe },
	}, handler.PushUnsubscribe))

	pub.POST("/groups", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupCreate },
	}, handler.CreateGroup))
	pub.GET("/groups/{code}", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupPing },
	}, handler.GetGroup))
	pub.POST("/groups/{code}/join", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupJoin },
	}, handler.JoinGroup))
	pub.POST("/groups/{code}/ping", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupPing },
	}, handler.PingGroup))
	pub.POST("/groups/{code}/leave", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupJoin },
	}, handler.LeaveGroup))
	// POST /groups/{code}/watch also serves owner ETA extensions (up to 8x30m + initial mint),
	// so it uses s.GroupJoin (15/5m) instead of sharing s.GroupCreate (10/10m) with POST /groups.
	pub.POST("/groups/{code}/watch", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupJoin },
	}, handler.CreateGroupWatch))
	pub.DELETE("/groups/{code}/watch", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		selectLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupJoin },
	}, handler.DeleteGroupWatch))
	pub.GET("/watch/{token}", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		noStore:         true,
		selectIPLimiter: func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.WatchIP },
	}, handler.GetWatch))

	// Slot K4: Collaborative planned trips & 1-tap live group activation
	pub.GET("/trips", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice: true,
		resolveActor:   true,
		noStore:        true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosMine },
	}, handler.ListPlannedTrips))
	pub.POST("/trips", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice: true,
		resolveActor:   true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupCreate },
	}, handler.CreatePlannedTrip))
	pub.DELETE("/trips/{id}", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice: true,
		resolveActor:   true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.SosUpdate },
	}, handler.DeletePlannedTrip))
	pub.POST("/trips/{id}/join", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice: true,
		resolveActor:   true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupJoin },
	}, handler.JoinPlannedTrip))
	pub.POST("/trips/{id}/activate-group", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice: true,
		resolveActor:   true,
		selectLimiter:  func(s *live.LiveRateLimiterSet) *live.SlidingWindowLimiter { return s.GroupCreate },
	}, handler.ActivatePlannedTripGroup))

	pub.GET("/stream", handler.wrapPublicLiveRoute(publicLiveEdgePolicy{
		optionalDevice:  true,
		allowQueryToken: true,
	}, handler.Stream))
}
