package env

import (
	"context"
	"encoding/json"
	"fmt"
	"math"
	"net/http"
	"os"
	"slices"
	"strings"
	"sync"
	"time"
)

type WeatherAtArrivalDto struct {
	Time              string  `json:"time"`
	TemperatureC      float64 `json:"temperatureC"`
	RidgeWindKmh      float64 `json:"ridgeWindKmh"`
	RidgeGustKmh      float64 `json:"ridgeGustKmh"`
	PrecipProbability int     `json:"precipProbability"`
	WeatherCode       int     `json:"weatherCode"`
}

type DailyWeatherDto struct {
	Date        string  `json:"date"`
	WeatherCode int     `json:"weatherCode"`
	TMaxC       float64 `json:"tMaxC"`
	TMinC       float64 `json:"tMinC"`
	PrecipMm    float64 `json:"precipMm"`
}

type MountainWeatherDto struct {
	ElevationM        float64              `json:"elevationM"`
	TemperatureC      float64              `json:"temperatureC"`
	ApparentTempC     float64              `json:"apparentTempC"`
	WeatherCode       int                  `json:"weatherCode"`
	WindSpeed10mKmh   float64              `json:"windSpeed10mKmh"`
	WindGustsKmh      float64              `json:"windGustsKmh"`
	RidgeWindPeakKmh  float64              `json:"ridgeWindPeakKmh"`
	RidgeWindNowKmh   float64              `json:"ridgeWindNowKmh"`
	RidgeGustNowKmh   float64              `json:"ridgeGustNowKmh"`
	RidgeWindPeakTime string               `json:"ridgeWindPeakTime"`
	RidgeWindSeverity string               `json:"ridgeWindSeverity"` // "none" | "warning" | "danger"
	FreezingLevelM    float64              `json:"freezingLevelM"`
	FreezingOnTrail   bool                 `json:"freezingOnTrail"`
	SnowDepthCm       float64              `json:"snowDepthCm"`
	MaxCapeJkg        float64              `json:"maxCapeJkg"`
	ThunderstormRisk  bool                 `json:"thunderstormRisk"`
	Attribution       string               `json:"attribution"`
	AtArrival         *WeatherAtArrivalDto `json:"atArrival"`
	Daily             []DailyWeatherDto    `json:"daily"`
	Rain3dMm          float64              `json:"rain3dMm"`
	Sunset            string               `json:"sunset,omitempty"`
}

type hourlyWeatherSlot struct {
	t                 time.Time
	temperatureC      float64
	ridgeWindKmh      float64
	ridgeGustKmh      float64
	precipProbability int
	weatherCode       int
}

type cachedWeatherPayload struct {
	base        MountainWeatherDto
	slots       []hourlyWeatherSlot
	windowStart time.Time
	windowEnd   time.Time
	todayDate   string
	fetchedAt   time.Time
	refNow      time.Time
}

var bucharestLoc = func() *time.Location {
	loc, err := time.LoadLocation("Europe/Bucharest")
	if err != nil {
		return time.FixedZone("EET", 2*3600)
	}
	return loc
}()

func parseBucharestTime(raw string) (time.Time, bool) {
	raw = strings.TrimSpace(raw)
	if raw == "" {
		return time.Time{}, false
	}
	if t, err := time.Parse(time.RFC3339Nano, raw); err == nil {
		return t.In(bucharestLoc), true
	}
	for _, layout := range []string{"2006-01-02T15:04", "2006-01-02T15:04:05"} {
		if t, err := time.ParseInLocation(layout, raw, bucharestLoc); err == nil {
			return t, true
		}
	}
	return time.Time{}, false
}

func round1(v float64) float64 {
	return math.Round(v*10) / 10
}

func safeFloatAt(s []float64, idx int) float64 {
	if idx >= 0 && idx < len(s) {
		return s[idx]
	}
	return 0
}

func safeFloatPtrAt(s []*float64, idx int) float64 {
	if idx >= 0 && idx < len(s) && s[idx] != nil && isFiniteFloat(*s[idx]) {
		return *s[idx]
	}
	return 0
}

func buildWindLevel(heights, speeds []*float64, idx int) (windLevel, bool) {
	if idx < 0 || idx >= len(heights) || idx >= len(speeds) {
		return windLevel{}, false
	}
	h, w := heights[idx], speeds[idx]
	if h == nil || w == nil || !isFiniteFloat(*h) || !isFiniteFloat(*w) || *h <= 0 || *w < 0 {
		return windLevel{}, false
	}
	return windLevel{heightM: *h, speedKmh: *w}, true
}

func ridgeWindSeverity(peakKmh float64) string {
	if peakKmh >= 85.0 {
		return "danger"
	}
	if peakKmh >= 60.0 {
		return "warning"
	}
	return "none"
}

// rawLevelWindFallback returns the 700 hPa wind at or above 2100 m, else the 800 hPa wind,
// falling back to the remaining levels when the preferred one is missing.
func rawLevelWindFallback(eleM float64, idx int, w700, w800, w850 []*float64) float64 {
	order := [][]*float64{w800, w700, w850}
	if eleM >= 2100 {
		order = [][]*float64{w700, w800, w850}
	}
	for _, s := range order {
		if idx >= 0 && idx < len(s) && s[idx] != nil && isFiniteFloat(*s[idx]) && *s[idx] >= 0 {
			return *s[idx]
		}
	}
	return 0
}

func safeIntAt(s []int, idx int) int {
	if idx >= 0 && idx < len(s) {
		return s[idx]
	}
	return 0
}

func (p *cachedWeatherPayload) toDto(arriveAt *time.Time, callTime time.Time, hasInjectedClock bool) *MountainWeatherDto {
	dto := p.base
	if len(p.base.Daily) > 0 {
		dto.Daily = slices.Clone(p.base.Daily)
	} else {
		dto.Daily = []DailyWeatherDto{}
	}
	dto.AtArrival = nil

	var arrivalSlot *hourlyWeatherSlot
	if arriveAt != nil && len(p.slots) > 0 {
		target := arriveAt.In(bucharestLoc)
		inWindow := true
		if !p.windowStart.IsZero() && target.Before(p.windowStart) {
			inWindow = false
		}
		if !p.windowEnd.IsZero() && target.After(p.windowEnd) {
			inWindow = false
		}
		if inWindow {
			bestIdx := -1
			var bestDiff time.Duration
			for i, slot := range p.slots {
				diff := slot.t.Sub(target)
				if diff < 0 {
					diff = -diff
				}
				if bestIdx < 0 || diff < bestDiff {
					bestIdx = i
					bestDiff = diff
				}
			}
			if bestIdx >= 0 && bestDiff <= time.Hour {
				slot := p.slots[bestIdx]
				arrivalSlot = &slot
				dto.AtArrival = &WeatherAtArrivalDto{
					Time:              slot.t.In(bucharestLoc).Format(time.RFC3339),
					TemperatureC:      slot.temperatureC,
					RidgeWindKmh:      slot.ridgeWindKmh,
					RidgeGustKmh:      slot.ridgeGustKmh,
					PrecipProbability: slot.precipProbability,
					WeatherCode:       slot.weatherCode,
				}
			}
		}
	}

	if len(p.slots) > 0 {
		nowB := callTime.In(bucharestLoc)
		if !hasInjectedClock && p.todayDate != "" && nowB.Format("2006-01-02") != p.todayDate && !p.refNow.IsZero() {
			nowB = p.refNow.Add(callTime.Sub(p.fetchedAt)).In(bucharestLoc)
		}
		currentHourStart := time.Date(nowB.Year(), nowB.Month(), nowB.Day(), nowB.Hour(), 0, 0, 0, bucharestLoc)

		curIdx := -1
		var curDiff time.Duration
		for i, slot := range p.slots {
			diff := slot.t.Sub(currentHourStart)
			if diff < 0 {
				diff = -diff
			}
			if curIdx < 0 || diff < curDiff {
				curIdx = i
				curDiff = diff
			}
		}
		if curIdx >= 0 && curDiff <= time.Hour {
			dto.RidgeWindNowKmh = p.slots[curIdx].ridgeWindKmh
			dto.RidgeGustNowKmh = p.slots[curIdx].ridgeGustKmh
		}

		// Reference hour: the arrival hour when given, else the current hour.
		refTime := currentHourStart
		refVal := math.Max(dto.RidgeWindNowKmh, dto.RidgeGustNowKmh)
		if arrivalSlot != nil {
			refTime = arrivalSlot.t.In(bucharestLoc)
			refVal = math.Max(arrivalSlot.ridgeWindKmh, arrivalSlot.ridgeGustKmh)
		}
		refDayEnd := time.Date(refTime.Year(), refTime.Month(), refTime.Day()+1, 0, 0, 0, 0, bucharestLoc)

		hasPeak := false
		peakVal := 0.0
		var peakTime time.Time
		for _, slot := range p.slots {
			slotB := slot.t.In(bucharestLoc)
			if slotB.Before(refTime) || !slotB.Before(refDayEnd) {
				continue
			}
			val := math.Max(slot.ridgeWindKmh, slot.ridgeGustKmh)
			if !hasPeak || val > peakVal {
				hasPeak = true
				peakVal = val
				peakTime = slotB
			}
		}
		if hasPeak {
			dto.RidgeWindPeakKmh = round1(peakVal)
			dto.RidgeWindSeverity = ridgeWindSeverity(dto.RidgeWindPeakKmh)
			if peakTime.After(refTime) && peakVal >= refVal+5.0 {
				dto.RidgeWindPeakTime = peakTime.Format("15:04")
			} else {
				dto.RidgeWindPeakTime = ""
			}
		}
	}

	return &dto
}

type GorgeFloodDto struct {
	BaselineMedianM3s float64 `json:"baselineMedianM3s"`
	BaselineP90M3s    float64 `json:"baselineP90M3s"`
	ForecastPeakM3s   float64 `json:"forecastPeakM3s"`
	RatioToMedian     float64 `json:"ratioToMedian"`
	Warning           bool    `json:"warning"`
	Severity          string  `json:"severity"` // "none" | "warning" | "danger"
	Attribution       string  `json:"attribution"`
}

type cachedEntry[T any] struct {
	val       T
	expiresAt time.Time
}

// memoMaxEntries caps every in-memory response cache so arbitrary keys cannot grow it unbounded.
const memoMaxEntries = 512

// storeMemo inserts into a cache map (caller holds the lock), first dropping expired
// entries and, if still full, the entry closest to expiry.
func storeMemo[T any](m map[string]cachedEntry[T], key string, entry cachedEntry[T], now time.Time) {
	if _, exists := m[key]; !exists && len(m) >= memoMaxEntries {
		for k, v := range m {
			if !now.Before(v.expiresAt) {
				delete(m, k)
			}
		}
		for len(m) >= memoMaxEntries {
			oldestKey := ""
			var oldest time.Time
			for k, v := range m {
				if oldestKey == "" || v.expiresAt.Before(oldest) {
					oldestKey, oldest = k, v.expiresAt
				}
			}
			delete(m, oldestKey)
		}
	}
	m[key] = entry
}

type EnvironmentService struct {
	client      *http.Client
	forecastURL string
	floodURL    string
	Now         func() time.Time
	mu          sync.Mutex
	weatherMemo map[string]cachedEntry[*cachedWeatherPayload]
	floodMemo   map[string]cachedEntry[*GorgeFloodDto]
}

func (s *EnvironmentService) currentTime() time.Time {
	if s != nil && s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

func NewEnvironmentService(client *http.Client, forecastURL, floodURL string) *EnvironmentService {
	if client == nil {
		client = &http.Client{Timeout: 8 * time.Second}
	}
	if forecastURL == "" {
		if strings.TrimSpace(os.Getenv("OPEN_METEO_API_KEY")) != "" {
			forecastURL = "https://customer-api.open-meteo.com/v1/forecast"
		} else {
			forecastURL = "https://api.open-meteo.com/v1/forecast"
		}
	}
	if floodURL == "" {
		floodURL = "https://flood-api.open-meteo.com/v1/flood"
	}
	return &EnvironmentService{
		client:      client,
		forecastURL: forecastURL,
		floodURL:    floodURL,
		weatherMemo: map[string]cachedEntry[*cachedWeatherPayload]{},
		floodMemo:   map[string]cachedEntry[*GorgeFloodDto]{},
	}
}

var DefaultEnvironmentService = NewEnvironmentService(nil, "", "")

func (s *EnvironmentService) FetchMountainWeather(ctx context.Context, lat, lon, maxEleM float64, arriveAt *time.Time) (*MountainWeatherDto, error) {
	eleParam := math.Max(200, math.Round(maxEleM/100.0)*100.0)
	cacheKey := fmt.Sprintf("%.2f:%.2f:%.0f", math.Round(lat*20)/20, math.Round(lon*20)/20, eleParam)
	callTime := s.currentTime()
	hasInjectedClock := s.Now != nil

	s.mu.Lock()
	if hit, ok := s.weatherMemo[cacheKey]; ok && callTime.Before(hit.expiresAt) {
		s.mu.Unlock()
		return hit.val.toDto(arriveAt, callTime, hasInjectedClock), nil
	}
	s.mu.Unlock()

	u := fmt.Sprintf(
		"%s?latitude=%.4f&longitude=%.4f&elevation=%.0f&current=temperature_2m,apparent_temperature,weather_code,wind_speed_10m,wind_gusts_10m,snow_depth&hourly=wind_speed_850hPa,wind_speed_800hPa,wind_speed_700hPa,wind_gusts_10m,geopotential_height_850hPa,geopotential_height_800hPa,geopotential_height_700hPa,freezing_level_height,cape,temperature_2m,precipitation_probability,weather_code&daily=weather_code,temperature_2m_max,temperature_2m_min,precipitation_sum,sunset&forecast_days=7&past_days=3&timezone=Europe%%2FBucharest",
		s.forecastURL, lat, lon, eleParam,
	)
	if key := strings.TrimSpace(os.Getenv("OPEN_METEO_API_KEY")); key != "" {
		u += "&apikey=" + key
	}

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
		return nil, fmt.Errorf("open-meteo status %d", resp.StatusCode)
	}

	var raw struct {
		Elevation float64 `json:"elevation"`
		Current   struct {
			Time       string  `json:"time"`
			Temp       float64 `json:"temperature_2m"`
			Apparent   float64 `json:"apparent_temperature"`
			Code       int     `json:"weather_code"`
			Wind10m    float64 `json:"wind_speed_10m"`
			Gusts10m   float64 `json:"wind_gusts_10m"`
			SnowDepthM float64 `json:"snow_depth"`
		} `json:"current"`
		Hourly struct {
			Time       []string   `json:"time"`
			Wind850    []*float64 `json:"wind_speed_850hPa"`
			Wind800    []*float64 `json:"wind_speed_800hPa"`
			Wind700    []*float64 `json:"wind_speed_700hPa"`
			Gusts10m   []*float64 `json:"wind_gusts_10m"`
			Height850  []*float64 `json:"geopotential_height_850hPa"`
			Height800  []*float64 `json:"geopotential_height_800hPa"`
			Height700  []*float64 `json:"geopotential_height_700hPa"`
			Freezing   []*float64 `json:"freezing_level_height"`
			Cape       []*float64 `json:"cape"`
			Temp       []*float64 `json:"temperature_2m"`
			PrecipProb []int      `json:"precipitation_probability"`
			Code       []int      `json:"weather_code"`
		} `json:"hourly"`
		Daily struct {
			Time      []string  `json:"time"`
			Code      []int     `json:"weather_code"`
			TMax      []float64 `json:"temperature_2m_max"`
			TMin      []float64 `json:"temperature_2m_min"`
			PrecipSum []float64 `json:"precipitation_sum"`
			Sunset    []string  `json:"sunset"`
		} `json:"daily"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return nil, err
	}

	// Determine today's date string and index in daily.time (3 past days + 7 forecast days).
	todayDate := ""
	if len(raw.Current.Time) >= 10 {
		todayDate = raw.Current.Time[:10]
	}
	todayIdx := -1
	if todayDate != "" {
		for i, d := range raw.Daily.Time {
			if d == todayDate {
				todayIdx = i
				break
			}
		}
	}
	if todayIdx < 0 && len(raw.Daily.Time) > 0 {
		if len(raw.Daily.Time) > 7 {
			todayIdx = len(raw.Daily.Time) - 7
		} else {
			todayIdx = 0
		}
		todayDate = raw.Daily.Time[todayIdx]
	}

	// Sum past 3 days precipitation and slice 7 forecast days starting today.
	rain3dMm := 0.0
	dailyOut := []DailyWeatherDto{}
	sunsetOut := ""
	if todayIdx >= 0 && len(raw.Daily.Time) > 0 {
		pastStart := todayIdx - 3
		if pastStart < 0 {
			pastStart = 0
		}
		for i := pastStart; i < todayIdx && i < len(raw.Daily.PrecipSum); i++ {
			rain3dMm += raw.Daily.PrecipSum[i]
		}
		rain3dMm = math.Round(rain3dMm*100) / 100

		endIdx := todayIdx + 7
		if endIdx > len(raw.Daily.Time) {
			endIdx = len(raw.Daily.Time)
		}
		dailyOut = make([]DailyWeatherDto, 0, endIdx-todayIdx)
		for i := todayIdx; i < endIdx; i++ {
			dailyOut = append(dailyOut, DailyWeatherDto{
				Date:        raw.Daily.Time[i],
				WeatherCode: safeIntAt(raw.Daily.Code, i),
				TMaxC:       safeFloatAt(raw.Daily.TMax, i),
				TMinC:       safeFloatAt(raw.Daily.TMin, i),
				PrecipMm:    safeFloatAt(raw.Daily.PrecipSum, i),
			})
		}

		if todayIdx < len(raw.Daily.Sunset) {
			if st, ok := parseBucharestTime(raw.Daily.Sunset[todayIdx]); ok {
				sunsetOut = st.In(bucharestLoc).Format(time.RFC3339)
			}
		}
	}

	// Determine hourly indices belonging to today (falling back to all indices when hourly.time is omitted).
	var todayIndices []int
	if len(raw.Hourly.Time) > 0 && todayDate != "" {
		for i, ts := range raw.Hourly.Time {
			if strings.HasPrefix(ts, todayDate) {
				todayIndices = append(todayIndices, i)
			}
		}
	}

	// Helper to compute interpolated ridge wind & gust at an hourly index.
	hourlyRidgeAndGust := func(i int) (float64, float64) {
		levels := make([]windLevel, 0, 3)
		if lv, ok := buildWindLevel(raw.Hourly.Height850, raw.Hourly.Wind850, i); ok {
			levels = append(levels, lv)
		}
		if lv, ok := buildWindLevel(raw.Hourly.Height800, raw.Hourly.Wind800, i); ok {
			levels = append(levels, lv)
		}
		if lv, ok := buildWindLevel(raw.Hourly.Height700, raw.Hourly.Wind700, i); ok {
			levels = append(levels, lv)
		}
		ridge := ridgeWindAt(eleParam, levels)
		if len(levels) == 0 {
			// No pressure level has a usable height: use the raw level wind by elevation.
			ridge = rawLevelWindFallback(eleParam, i, raw.Hourly.Wind700, raw.Hourly.Wind800, raw.Hourly.Wind850)
		}
		return round1(ridge), round1(safeFloatPtrAt(raw.Hourly.Gusts10m, i))
	}

	// Fallback ridge peak for responses without hourly.time (when slots are present, toDto computes future-only peak).
	ridgePeak := raw.Current.Gusts10m
	if len(raw.Hourly.Time) == 0 {
		nHourly := max(len(raw.Hourly.Wind850), len(raw.Hourly.Wind800), len(raw.Hourly.Wind700), len(raw.Hourly.Gusts10m))
		for i := 0; i < nHourly; i++ {
			rw, gw := hourlyRidgeAndGust(i)
			if v := math.Max(rw, gw); v > ridgePeak {
				ridgePeak = v
			}
		}
	}
	windSeverity := ridgeWindSeverity(ridgePeak)

	minFreezing := 9999.0
	if len(todayIndices) > 0 {
		for _, idx := range todayIndices {
			if fz := safeFloatPtrAt(raw.Hourly.Freezing, idx); fz > 0 && fz < minFreezing {
				minFreezing = fz
			}
		}
	} else {
		for i := range raw.Hourly.Freezing {
			if fz := safeFloatPtrAt(raw.Hourly.Freezing, i); fz > 0 && fz < minFreezing {
				minFreezing = fz
			}
		}
	}
	if minFreezing == 9999.0 {
		minFreezing = 0
	}

	maxCape := 0.0
	if len(todayIndices) > 0 {
		for _, idx := range todayIndices {
			if c := safeFloatPtrAt(raw.Hourly.Cape, idx); c > maxCape {
				maxCape = c
			}
		}
	} else {
		for i := range raw.Hourly.Cape {
			if c := safeFloatPtrAt(raw.Hourly.Cape, i); c > maxCape {
				maxCape = c
			}
		}
	}

	// Build timestamp-indexed hourly slots for atArrival, current-hour, and remaining-today peak lookups.
	slots := make([]hourlyWeatherSlot, 0, len(raw.Hourly.Time))
	for i, ts := range raw.Hourly.Time {
		parsed, ok := parseBucharestTime(ts)
		if !ok {
			continue
		}
		ridgeW, gustW := hourlyRidgeAndGust(i)
		slots = append(slots, hourlyWeatherSlot{
			t:                 parsed,
			temperatureC:      safeFloatPtrAt(raw.Hourly.Temp, i),
			ridgeWindKmh:      ridgeW,
			ridgeGustKmh:      gustW,
			precipProbability: safeIntAt(raw.Hourly.PrecipProb, i),
			weatherCode:       safeIntAt(raw.Hourly.Code, i),
		})
	}

	var windowStart, windowEnd time.Time
	if len(slots) > 0 {
		windowStart = slots[0].t.Add(-30 * time.Minute)
		windowEnd = slots[len(slots)-1].t.Add(30 * time.Minute)
		if todayDate != "" {
			if todayStart, errDay := time.ParseInLocation("2006-01-02", todayDate, bucharestLoc); errDay == nil {
				windowStart = todayStart
				if curT, ok := parseBucharestTime(raw.Current.Time); ok {
					if minus2h := curT.Add(-2 * time.Hour); minus2h.Before(windowStart) {
						windowStart = minus2h
					}
				}
				sevenDayEnd := todayStart.AddDate(0, 0, 7)
				if sevenDayEnd.Before(windowEnd) {
					windowEnd = sevenDayEnd
				}
			}
		}
	}

	refNow := callTime.In(bucharestLoc)
	if !hasInjectedClock {
		if curT, ok := parseBucharestTime(raw.Current.Time); ok && curT.Format("2006-01-02") != refNow.Format("2006-01-02") {
			refNow = curT
		}
	}

	payload := &cachedWeatherPayload{
		base: MountainWeatherDto{
			ElevationM:        raw.Elevation,
			TemperatureC:      raw.Current.Temp,
			ApparentTempC:     raw.Current.Apparent,
			WeatherCode:       raw.Current.Code,
			WindSpeed10mKmh:   raw.Current.Wind10m,
			WindGustsKmh:      raw.Current.Gusts10m,
			RidgeWindPeakKmh:  round1(ridgePeak),
			RidgeWindSeverity: windSeverity,
			FreezingLevelM:    minFreezing,
			FreezingOnTrail:   (minFreezing > 0 && minFreezing <= eleParam+150) || raw.Current.Temp <= 0.5,
			SnowDepthCm:       math.Round(raw.Current.SnowDepthM * 100),
			MaxCapeJkg:        maxCape,
			ThunderstormRisk:  maxCape >= 800 || raw.Current.Code == 95 || raw.Current.Code == 96 || raw.Current.Code == 99,
			Attribution:       "Weather data by Open-Meteo.com (CC BY 4.0)",
			Daily:             dailyOut,
			Rain3dMm:          rain3dMm,
			Sunset:            sunsetOut,
		},
		slots:       slots,
		windowStart: windowStart,
		windowEnd:   windowEnd,
		todayDate:   todayDate,
		fetchedAt:   callTime,
		refNow:      refNow,
	}

	s.mu.Lock()
	storeMemo(s.weatherMemo, cacheKey, cachedEntry[*cachedWeatherPayload]{val: payload, expiresAt: callTime.Add(30 * time.Minute)}, callTime)
	s.mu.Unlock()
	return payload.toDto(arriveAt, callTime, hasInjectedClock), nil
}

func (s *EnvironmentService) FetchGorgeFloodRisk(ctx context.Context, lat, lon float64) (*GorgeFloodDto, error) {
	cacheKey := fmt.Sprintf("%.2f:%.2f", math.Round(lat*20)/20, math.Round(lon*20)/20)
	s.mu.Lock()
	if hit, ok := s.floodMemo[cacheKey]; ok && time.Now().Before(hit.expiresAt) {
		s.mu.Unlock()
		return hit.val, nil
	}
	s.mu.Unlock()

	u := fmt.Sprintf(
		"%s?latitude=%.4f&longitude=%.4f&daily=river_discharge,river_discharge_max&past_days=92&forecast_days=3",
		s.floodURL, lat, lon,
	)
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
		return nil, fmt.Errorf("glofas status %d", resp.StatusCode)
	}

	var raw struct {
		Daily struct {
			Discharge []float64 `json:"river_discharge"`
			Max       []float64 `json:"river_discharge_max"`
		} `json:"daily"`
	}
	if err := json.NewDecoder(resp.Body).Decode(&raw); err != nil {
		return nil, err
	}
	total := len(raw.Daily.Discharge)
	if total < 10 {
		return nil, fmt.Errorf("insufficient glofas series")
	}
	histEnd := total - 3
	if histEnd < 5 {
		histEnd = total / 2
	}
	hist := slices.Clone(raw.Daily.Discharge[:histEnd])
	slices.Sort(hist)
	median := hist[len(hist)/2]
	p90 := hist[int(float64(len(hist)-1)*0.90)]

	forecastPeak := 0.0
	for i := histEnd; i < len(raw.Daily.Max); i++ {
		if raw.Daily.Max[i] > forecastPeak {
			forecastPeak = raw.Daily.Max[i]
		}
	}
	ratio := 1.0
	if median > 0.05 {
		ratio = math.Round((forecastPeak/median)*100) / 100
	}
	severity := "none"
	if forecastPeak >= math.Max(10.0, 4.0*median) && forecastPeak > p90 {
		severity = "danger"
	} else if forecastPeak >= math.Max(5.0, 2.5*median) && forecastPeak > p90 {
		severity = "warning"
	}

	dto := &GorgeFloodDto{
		BaselineMedianM3s: math.Round(median*100) / 100,
		BaselineP90M3s:    math.Round(p90*100) / 100,
		ForecastPeakM3s:   math.Round(forecastPeak*100) / 100,
		RatioToMedian:     ratio,
		Warning:           severity != "none",
		Severity:          severity,
		Attribution:       "Copernicus GloFAS via Open-Meteo (CC BY 4.0)",
	}
	s.mu.Lock()
	storeMemo(s.floodMemo, cacheKey, cachedEntry[*GorgeFloodDto]{val: dto, expiresAt: time.Now().Add(3 * time.Hour)}, time.Now())
	s.mu.Unlock()
	return dto, nil
}
