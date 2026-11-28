package env

import (
	"cmp"
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"net/url"
	"os"
	"slices"
	"strconv"
	"strings"
	"sync"
	"time"

	"pocketbase/util"
)

const (
	mapillaryAttribution = "© Mapillary contributors (CC BY-SA 4.0)"
	mapillaryMaxDistM    = 50.0
	mapillaryMaxAgeYears = 6
)

type StreetPhotoDto struct {
	ID          string  `json:"id"`
	Provider    string  `json:"provider"` // "kartaview" | "mapillary"
	ThumbUrl    string  `json:"thumbUrl"`
	FullUrl     string  `json:"fullUrl"`
	Lat         float64 `json:"lat"`
	Lon         float64 `json:"lon"`
	Heading     float64 `json:"heading"`
	CapturedAt  string  `json:"capturedAt"`
	DistanceM   float64 `json:"distanceM"`
	Attribution string  `json:"attribution"`
	Creator     string  `json:"creator,omitempty"`
}

type StreetPreviewService struct {
	client          *http.Client
	kartaViewURL    string
	mapillaryURL    string
	mapillaryToken  string
	Now             func() time.Time
	mu              sync.Mutex
	memo            map[string]cachedEntry[[]StreetPhotoDto]
	precomputedMemo map[string]cachedEntry[*StreetPhotoDto]
}

func (s *StreetPreviewService) now() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

func resolveMapillaryEnvToken() string {
	for _, key := range []string{"MAPILLARY_TOKEN", "MAPILLARY_ACCESS_TOKEN", "MAPILLARY_CLIENT_TOKEN"} {
		if tok := strings.TrimSpace(os.Getenv(key)); tok != "" {
			return tok
		}
	}
	return ""
}

func NewStreetPreviewService(client *http.Client, kvURL, mlyURL, mlyToken string) *StreetPreviewService {
	if client == nil {
		client = &http.Client{Timeout: 8 * time.Second}
	}
	if kvURL == "" {
		kvURL = "https://api.kartaview.org/2.0/photo/"
	}
	if mlyURL == "" {
		mlyURL = "https://graph.mapillary.com/images"
	}
	return &StreetPreviewService{
		client:          client,
		kartaViewURL:    kvURL,
		mapillaryURL:    mlyURL,
		mapillaryToken:  strings.TrimSpace(mlyToken),
		Now:             time.Now,
		memo:            map[string]cachedEntry[[]StreetPhotoDto]{},
		precomputedMemo: map[string]cachedEntry[*StreetPhotoDto]{},
	}
}

var DefaultStreetPreviewService = NewStreetPreviewService(nil, "", "", resolveMapillaryEnvToken())

const (
	streetPreviewSuccessTTL = 24 * time.Hour
	streetPreviewFailureTTL = 5 * time.Minute
)

func (s *StreetPreviewService) effectiveMapillaryToken() string {
	if s != nil && s.mapillaryToken != "" {
		return s.mapillaryToken
	}
	return resolveMapillaryEnvToken()
}

func (s *StreetPreviewService) FetchNearby(ctx context.Context, lat, lon float64) ([]StreetPhotoDto, error) {
	cacheKey := fmt.Sprintf("%.4f:%.4f", lat, lon)
	now := s.now()
	s.mu.Lock()
	if hit, ok := s.memo[cacheKey]; ok && now.Before(hit.expiresAt) {
		s.mu.Unlock()
		return hit.val, nil
	}
	s.mu.Unlock()

	var (
		photos []StreetPhotoDto
		mlyErr error
		kvErr  error
	)

	token := s.effectiveMapillaryToken()
	if token != "" {
		photos, mlyErr = s.fetchMapillary(ctx, lat, lon, token)
	}
	if len(photos) == 0 {
		var kvPhotos []StreetPhotoDto
		kvPhotos, kvErr = s.fetchKartaView(ctx, lat, lon)
		photos = kvPhotos
		slices.SortFunc(photos, func(a, b StreetPhotoDto) int {
			return cmp.Compare(a.DistanceM, b.DistanceM)
		})
	}
	if len(photos) > 8 {
		photos = photos[:8]
	}

	var firstErr error
	if mlyErr != nil {
		firstErr = mlyErr
	} else if kvErr != nil {
		firstErr = kvErr
	}

	ttl := streetPreviewSuccessTTL
	if firstErr != nil {
		// Never cache failed upstream lookups as "no photos" for 24h.
		ttl = streetPreviewFailureTTL
	}

	storeNow := s.now()
	s.mu.Lock()
	storeMemo(s.memo, cacheKey, cachedEntry[[]StreetPhotoDto]{val: photos, expiresAt: storeNow.Add(ttl)}, storeNow)
	s.mu.Unlock()

	if len(photos) == 0 && firstErr != nil {
		return nil, firstErr
	}
	return photos, nil
}

func parseFlexFloat(v any) float64 {
	switch val := v.(type) {
	case float64:
		return val
	case int:
		return float64(val)
	case int64:
		return float64(val)
	case json.Number:
		f, _ := val.Float64()
		return f
	case string:
		f, _ := strconv.ParseFloat(strings.TrimSpace(val), 64)
		return f
	default:
		return 0
	}
}

func (s *StreetPreviewService) fetchKartaView(ctx context.Context, lat, lon float64) ([]StreetPhotoDto, error) {
	u := fmt.Sprintf("%s?lat=%.6f&lng=%.6f&radius=400&itemsPerPage=8", s.kartaViewURL, lat, lon)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	resp, err := s.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("kartaview HTTP %d", resp.StatusCode)
	}
	var raw struct {
		Result struct {
			Data []map[string]any `json:"data"`
		} `json:"result"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return nil, err
	}
	out := make([]StreetPhotoDto, 0, len(raw.Result.Data))
	for _, item := range raw.Result.Data {
		pLat := parseFlexFloat(item["lat"])
		pLon := parseFlexFloat(item["lng"])
		thumb, _ := item["imageLthUrl"].(string)
		full, _ := item["imageProcUrl"].(string)
		if thumb == "" {
			thumb, _ = item["fileurlLTh"].(string)
		}
		if full == "" {
			full = thumb
		}
		if thumb == "" || (pLat == 0 && pLon == 0) {
			continue
		}
		shotDate, _ := item["shotDate"].(string)
		if len(shotDate) >= 10 {
			shotDate = shotDate[:10]
		}
		creator, _ := item["username"].(string)
		if creator == "" {
			creator, _ = item["author"].(string)
		}
		out = append(out, StreetPhotoDto{
			ID:          fmt.Sprintf("kv-%v", item["id"]),
			Provider:    "kartaview",
			ThumbUrl:    thumb,
			FullUrl:     full,
			Lat:         pLat,
			Lon:         pLon,
			Heading:     parseFlexFloat(item["heading"]),
			CapturedAt:  shotDate,
			DistanceM:   math.Round(util.HaversineDistanceMeters(lat, lon, pLat, pLon)),
			Attribution: "© KartaView contributors (CC BY-SA 4.0)",
			Creator:     strings.TrimSpace(creator),
		})
	}
	return out, nil
}

type mapillaryCandidate struct {
	dto          StreetPhotoDto
	isPano       bool
	qualityScore float64
	capturedAtMs int64
}

func (s *StreetPreviewService) fetchMapillary(ctx context.Context, lat, lon float64, token string) ([]StreetPhotoDto, error) {
	// Mapillary API v4 strictly enforces bbox < 0.01 degrees square; use a tight bbox
	// covering >= 50 m around (lat, lon).
	const dLat = 0.0007 // ~78 m
	dLon := 75.0 / (111320.0 * math.Max(0.2, math.Cos(lat*math.Pi/180.0)))
	dLon = math.Min(0.0045, math.Max(dLat, dLon))

	u := fmt.Sprintf(
		"%s?bbox=%.6f,%.6f,%.6f,%.6f&fields=id,geometry,computed_geometry,compass_angle,captured_at,is_pano,quality_score,creator,thumb_1024_url&limit=20",
		s.mapillaryURL, lon-dLon, lat-dLat, lon+dLon, lat+dLat,
	)
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "OAuth "+token)
	resp, err := s.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("mapillary HTTP %d", resp.StatusCode)
	}
	var raw struct {
		Data []struct {
			ID               string  `json:"id"`
			CompassAngle     float64 `json:"compass_angle"`
			CapturedAt       int64   `json:"captured_at"`
			IsPano           bool    `json:"is_pano"`
			QualityScore     float64 `json:"quality_score"`
			Thumb1024        string  `json:"thumb_1024_url"`
			Creator          struct {
				Username string `json:"username"`
			} `json:"creator"`
			Geometry struct {
				Coordinates []float64 `json:"coordinates"`
			} `json:"geometry"`
			ComputedGeometry struct {
				Coordinates []float64 `json:"coordinates"`
			} `json:"computed_geometry"`
		} `json:"data"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return nil, err
	}

	cutoff := s.now().UTC().AddDate(-mapillaryMaxAgeYears, 0, 0)
	candidates := make([]mapillaryCandidate, 0, len(raw.Data))
	for _, it := range raw.Data {
		if it.Thumb1024 == "" {
			continue
		}
		coords := it.Geometry.Coordinates
		if len(it.ComputedGeometry.Coordinates) >= 2 {
			coords = it.ComputedGeometry.Coordinates
		}
		if len(coords) < 2 {
			continue
		}
		pLon, pLat := coords[0], coords[1]
		dist := util.HaversineDistanceMeters(lat, lon, pLat, pLon)
		if dist > mapillaryMaxDistM {
			continue
		}
		if it.CapturedAt <= 0 {
			continue
		}
		capTime := time.UnixMilli(it.CapturedAt).UTC()
		if capTime.Before(cutoff) {
			continue
		}
		candidates = append(candidates, mapillaryCandidate{
			dto: StreetPhotoDto{
				ID:          "mly-" + it.ID,
				Provider:    "mapillary",
				ThumbUrl:    it.Thumb1024,
				FullUrl:     it.Thumb1024,
				Lat:         pLat,
				Lon:         pLon,
				Heading:     it.CompassAngle,
				CapturedAt:  capTime.Format("2006-01-02"),
				DistanceM:   math.Round(dist),
				Attribution: mapillaryAttribution,
				Creator:     strings.TrimSpace(it.Creator.Username),
			},
			isPano:       it.IsPano,
			qualityScore: it.QualityScore,
			capturedAtMs: it.CapturedAt,
		})
	}

	slices.SortFunc(candidates, func(a, b mapillaryCandidate) int {
		if c := cmp.Compare(a.dto.DistanceM, b.dto.DistanceM); c != 0 {
			return c
		}
		if a.isPano != b.isPano {
			if a.isPano {
				return -1
			}
			return 1
		}
		if c := cmp.Compare(b.qualityScore, a.qualityScore); c != 0 {
			return c
		}
		if c := cmp.Compare(b.capturedAtMs, a.capturedAtMs); c != 0 {
			return c
		}
		return cmp.Compare(a.dto.ID, b.dto.ID)
	})

	out := make([]StreetPhotoDto, len(candidates))
	for i, c := range candidates {
		out[i] = c.dto
	}
	return out, nil
}

func (s *StreetPreviewService) mapillaryGraphImageURL(imageID string) string {
	base := strings.TrimRight(s.mapillaryURL, "/")
	base = strings.TrimSuffix(base, "/images")
	if base == "" {
		base = "https://graph.mapillary.com"
	}
	return base + "/" + url.PathEscape(imageID)
}

func stringFromMeta(meta map[string]any, key string) string {
	v, ok := meta[key]
	if !ok || v == nil {
		return ""
	}
	if s, ok := v.(string); ok {
		return strings.TrimSpace(s)
	}
	return ""
}

func formatMetaCapturedAt(v any) string {
	switch val := v.(type) {
	case string:
		s := strings.TrimSpace(val)
		if len(s) >= 10 {
			return s[:10]
		}
		return s
	case float64:
		if val > 0 {
			return time.UnixMilli(int64(val)).UTC().Format("2006-01-02")
		}
	case int64:
		if val > 0 {
			return time.UnixMilli(val).UTC().Format("2006-01-02")
		}
	}
	return ""
}

// ResolvePrecomputedMapillary resolves a precomputed trails.mapillary_start metadata
// object (`image_id`, `lat`, `lon`, `captured_at`, `is_pano`, `creator_username`),
// fetching `thumb_1024_url` from the Mapillary Graph API (cached 24h) when a token is configured.
func (s *StreetPreviewService) ResolvePrecomputedMapillary(
	ctx context.Context,
	meta map[string]any,
	trailLat, trailLon float64,
) (*StreetPhotoDto, error) {
	if len(meta) == 0 {
		return nil, nil
	}
	imageID := stringFromMeta(meta, "image_id")
	if imageID == "" {
		return nil, nil
	}

	pLat := parseFlexFloat(meta["lat"])
	pLon := parseFlexFloat(meta["lon"])
	creator := stringFromMeta(meta, "creator_username")
	capStr := formatMetaCapturedAt(meta["captured_at"])
	var distM float64
	if (trailLat != 0 || trailLon != 0) && (pLat != 0 || pLon != 0) {
		distM = math.Round(util.HaversineDistanceMeters(trailLat, trailLon, pLat, pLon))
	}

	baseDto := StreetPhotoDto{
		ID:          "mly-" + imageID,
		Provider:    "mapillary",
		Lat:         pLat,
		Lon:         pLon,
		CapturedAt:  capStr,
		DistanceM:   distM,
		Attribution: mapillaryAttribution,
		Creator:     creator,
	}

	token := s.effectiveMapillaryToken()
	if token == "" {
		return &baseDto, nil
	}

	now := s.now()
	s.mu.Lock()
	if s.precomputedMemo == nil {
		s.precomputedMemo = map[string]cachedEntry[*StreetPhotoDto]{}
	}
	if hit, ok := s.precomputedMemo[imageID]; ok && now.Before(hit.expiresAt) {
		s.mu.Unlock()
		if hit.val == nil {
			return nil, nil
		}
		cloned := *hit.val
		cloned.DistanceM = distM
		if pLat != 0 || pLon != 0 {
			cloned.Lat = pLat
			cloned.Lon = pLon
		}
		if creator != "" {
			cloned.Creator = creator
		}
		if capStr != "" {
			cloned.CapturedAt = capStr
		}
		return &cloned, nil
	}
	s.mu.Unlock()

	u := s.mapillaryGraphImageURL(imageID) + "?fields=id,thumb_1024_url,compass_angle,captured_at,is_pano,creator"
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, u, nil)
	if err != nil {
		return nil, err
	}
	req.Header.Set("Authorization", "OAuth "+token)
	resp, err := s.client.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("mapillary image HTTP %d", resp.StatusCode)
	}

	var raw struct {
		ID           string  `json:"id"`
		Thumb1024    string  `json:"thumb_1024_url"`
		CompassAngle float64 `json:"compass_angle"`
		CapturedAt   int64   `json:"captured_at"`
		Creator      struct {
			Username string `json:"username"`
		} `json:"creator"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return nil, err
	}

	baseDto.ThumbUrl = raw.Thumb1024
	baseDto.FullUrl = raw.Thumb1024
	baseDto.Heading = raw.CompassAngle
	if baseDto.Creator == "" {
		baseDto.Creator = strings.TrimSpace(raw.Creator.Username)
	}
	if baseDto.CapturedAt == "" && raw.CapturedAt > 0 {
		baseDto.CapturedAt = time.UnixMilli(raw.CapturedAt).UTC().Format("2006-01-02")
	}

	storeNow := s.now()
	stored := baseDto
	s.mu.Lock()
	if s.precomputedMemo == nil {
		s.precomputedMemo = map[string]cachedEntry[*StreetPhotoDto]{}
	}
	storeMemo(s.precomputedMemo, imageID, cachedEntry[*StreetPhotoDto]{val: &stored, expiresAt: storeNow.Add(streetPreviewSuccessTTL)}, storeNow)
	s.mu.Unlock()

	return &baseDto, nil
}
