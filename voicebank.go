package skua

import (
	"context"
	"fmt"
	"hash/fnv"
	"math"
	"strings"
	"time"
)

// TemplateVoicer is a Voicer backed by a built-in bank of written lines. It
// needs no key and no network, so the skua always has a voice. Lines vary by
// weather bucket and voice level, and the pick is seeded by day and place so
// it changes daily without flickering between requests.
type TemplateVoicer struct{}

// NewTemplateVoicer builds the built-in voice.
func NewTemplateVoicer() *TemplateVoicer {
	return &TemplateVoicer{}
}

// voiceBucket is a coarse weather situation the line bank is keyed by.
type voiceBucket string

// Line bank buckets, ordered from most to least urgent in bucketFor.
const (
	bucketStorm      voiceBucket = "storm"
	bucketSnow       voiceBucket = "snow"
	bucketRain       voiceBucket = "rain"
	bucketDrizzle    voiceBucket = "drizzle"
	bucketFog        voiceBucket = "fog"
	bucketHot        voiceBucket = "hot"
	bucketCold       voiceBucket = "cold"
	bucketWind       voiceBucket = "wind"
	bucketOvercast   voiceBucket = "overcast"
	bucketPartly     voiceBucket = "partly"
	bucketClearDay   voiceBucket = "clearday"
	bucketClearNight voiceBucket = "clearnight"
)

// rainRateMM is the current precipitation rate in millimeters at or above which
// the sky counts as raining whatever the condition string says.
const rainRateMM = 0.5

// bucketFor classifies a forecast into a line bank bucket. Active weather wins,
// then temperature extremes, then wind, then sky cover. A measurable
// precipitation rate counts as rain even when the condition string lags.
func bucketFor(f Forecast) voiceBucket {
	c := f.Current
	return bucketForWeather(c.Condition, c.PrecipMM, c.ApparentTempC, c.WindKph, c.WindGustKph, c.IsDay)
}

// bucketForWeather classifies one reading, now or a forecast hour, by the
// rules bucketFor describes.
func bucketForWeather(condition string, precipMM, apparentC, windKph, gustKph float64, isDay bool) voiceBucket {
	c := strings.ToLower(condition)
	switch {
	case strings.Contains(c, "thunder"):
		return bucketStorm
	case strings.Contains(c, "snow"), strings.Contains(c, "sleet"), strings.Contains(c, "ice"),
		strings.Contains(c, "freezing"):
		return bucketSnow
	case strings.Contains(c, "rain"), strings.Contains(c, "shower"):
		return bucketRain
	case strings.Contains(c, "drizzle"):
		return bucketDrizzle
	case precipMM >= rainRateMM:
		return bucketRain
	case strings.Contains(c, "fog"), strings.Contains(c, "mist"):
		return bucketFog
	}
	switch {
	case apparentC >= 33:
		return bucketHot
	case apparentC <= 0:
		return bucketCold
	case gustKph >= 55, windKph >= 35:
		return bucketWind
	}
	switch {
	case strings.Contains(c, "overcast"), c == "cloudy", strings.Contains(c, "mostly cloudy"):
		return bucketOvercast
	case strings.Contains(c, "partly"), strings.Contains(c, "mainly"), strings.Contains(c, "cloud"):
		return bucketPartly
	}
	if isDay {
		return bucketClearDay
	}
	return bucketClearNight
}

// voiceLines is the line bank: one list per bucket per level. Placeholders in
// braces are filled from the forecast. This bank is the product's soul; it only
// ever grows.
var voiceLines = map[voiceBucket]map[VoiceLevel][]string{
	bucketStorm: {
		LevelBonxie: {
			"Thunderstorms around, {temp} with gusts to {gust}. Indoors and away from the windows until it passes.",
			"Lightning in the area. Wait for half an hour of quiet after the last thunder before heading back out.",
			"Storms overhead. Stay in, keep away from the windows, and keep the radar open.",
		},
		LevelPlain: {
			"Thunderstorms in the area. Stay indoors and away from windows.",
			"Lightning nearby. Postpone anything outdoors.",
			"Active storms right now. Keep an eye on the radar.",
		},
	},
	bucketSnow: {
		LevelBonxie: {
			"{temp} and snowing. Roads will be slick. Leave early and leave room.",
			"Snow at {temp}. Stopping distances double on snow. Go slow.",
			"Snow coming down, {temp}, wind {wind}. Boots with grip and a scarf for the walk.",
		},
		LevelPlain: {
			"Snow is falling. Allow extra time and drive gently.",
			"Wintry conditions. Watch for slick surfaces.",
			"Snow today. Layer up before heading out.",
		},
	},
	bucketRain: {
		LevelBonxie: {
			"Rain, {temp}. Steady for now. Hood up.",
			"Raining, {temp}. The swallows are sitting it out under the bridges. Wait for a break if you can.",
			"Rain coming down at {temp}. Check the radar for the back edge.",
		},
		LevelPlain: {
			"Rain at the moment. Take an umbrella.",
			"Wet conditions. Plan for slower travel.",
			"Steady rain. A jacket will serve you well.",
		},
	},
	bucketDrizzle: {
		LevelBonxie: {
			"Drizzle at {temp}. Gray and damp. A hood will do.",
			"Fine drizzle at {temp}. Not enough to cancel anything.",
			"{temp} and drizzle on and off. A hood covers it.",
		},
		LevelPlain: {
			"Light drizzle. A hood should be enough.",
			"Misting rain around. Roads may be slick.",
			"A little drizzle. Nothing a jacket cannot handle.",
		},
	},
	bucketFog: {
		LevelBonxie: {
			"Fog at {temp}, and visibility is short. Allow extra time and keep the headlights on.",
			"Fog at {temp}. Leave extra room behind the car ahead.",
			"Thick fog at {temp}. Drive slow, use low beams, and leave room ahead.",
		},
		LevelPlain: {
			"Fog is reducing visibility. Use low beams and extra distance.",
			"A foggy start. Take it slow on the road.",
			"Thick air out there. Allow extra time.",
		},
	},
	bucketHot: {
		LevelBonxie: {
			"{temp}, feels like {feels}. Vultures will be up on the thermals. Stay in the shade and drink water.",
			"Feels like {feels} out there. Do the outdoor work early or late, and keep water close.",
			"{temp} and humid, feels like {feels}. The gulls are standing with their bills open. Take it slow.",
		},
		LevelPlain: {
			"Dangerous heat, feeling like {feels}. Hydrate and limit time outside.",
			"It feels like {feels} out there. Take the heat seriously.",
			"Extreme heat today. Water, shade, and short exposure.",
		},
	},
	bucketCold: {
		LevelBonxie: {
			"{temp}, feels like {feels}. The birds are fluffed up against it. Wear layers.",
			"Feels like {feels}. Hat, gloves, and a shorter walk than usual.",
			"{temp} and sharp. Cover what's exposed and give the car a minute to warm.",
		},
		LevelPlain: {
			"Below freezing, feeling like {feels}. Dress in layers.",
			"Bitter cold today. Cover exposed skin.",
			"Feels like {feels}. Keep outdoor time short.",
		},
	},
	bucketWind: {
		LevelBonxie: {
			"Wind {wind}, gusting {gust}. Leave the umbrella at home.",
			"Gusts to {gust}. Hold the car door, and bring in anything light from the porch.",
			"{wind} with gusts to {gust}. If you can, plan the walk home with the wind at your back.",
		},
		LevelPlain: {
			"Strong wind with gusts near {gust}. Secure loose items.",
			"Blustery conditions today. Mind doors and awnings.",
			"Gusts to {gust}. Hold onto hats and plans.",
		},
	},
	bucketOvercast: {
		LevelBonxie: {
			"Gray and {temp}. Nothing in the way of plans.",
			"Overcast at {temp}. A quiet sky and a short notebook entry.",
			"{temp} under full cloud. Even light for anything outdoors.",
		},
		LevelPlain: {
			"A gray, quiet sky today. Comfortable for getting things done.",
			"Overcast through the day. No surprises up there.",
			"Cloud cover overhead. Calm and steady conditions.",
		},
	},
	bucketPartly: {
		LevelBonxie: {
			"{temp}, sun and cloud taking turns. Good enough to get out.",
			"{temp} with clouds coming and going. Worth an hour outside.",
			"Partly cloudy, {temp}, wind {wind}. Fine for anything outside.",
		},
		LevelPlain: {
			"A mix of sun and cloud, around {temp}. A pleasant stretch.",
			"Partly cloudy and mild. Good conditions overall.",
			"Broken cloud today with {temp}. Easy weather.",
		},
	},
	bucketClearDay: {
		LevelBonxie: {
			"{temp} and clear. Get outside for a while.",
			"Clear skies, {temp}, wind {wind}. Sunscreen if you're out long.",
			"Sunny and {temp}, {trend}. A good day to be out.",
		},
		LevelPlain: {
			"Clear skies and {temp}. A fine day to be outside.",
			"Full sun today at {temp}. Sunscreen is wise.",
			"Bright and clear, {temp}. Enjoy it.",
		},
	},
	bucketClearNight: {
		LevelBonxie: {
			"Clear tonight, {temp}. Step out and look up before bed.",
			"Clear and {temp}. Give your eyes ten minutes outside and more stars show.",
			"{temp} and a clear sky. Good night to find the moon.",
		},
		LevelPlain: {
			"A clear night at {temp}. Good stargazing weather.",
			"Calm and clear this evening, {temp}.",
			"Clear skies overnight with {temp}. Rest easy.",
		},
	},
}

// rareLine is a Bonxie line held back so it stays a treat: an anecdote from her
// canon, or an island word.
type rareLine struct {
	// text is the line, with the same placeholders as the bank.
	text string
	// every is the length of the line's cycle in days. It appears on one of them.
	every int
}

// bonxieRare holds Bonxie's rationed lines per bucket. Stories come round about
// every three weeks or a month, island words about once a week.
var bonxieRare = map[voiceBucket][]rareLine{
	bucketFog: {
		{text: "Fog, {temp}. I once waited three days on a sea stack for fog like this to lift. Drive slow.", every: 21},
	},
	bucketWind: {
		{text: "Gusts to {gust}. Forty summers on a cliff and I still lean into wind like this. Secure loose things outside.", every: 21},
	},
	bucketClearNight: {
		{text: "Clear and {temp}. I've seen the northern lights more times than I can count, and I still go out on nights like this.", every: 21},
	},
	bucketDrizzle: {
		{text: "Drizzle and {temp}. Dreich, we'd call it on the islands. A hood will do.", every: 7},
	},
	bucketRain: {
		{text: "Rain at {temp}. Agnes, who counted puffins, put the kettle on whenever it rained like this.", every: 30},
	},
}

// rareFor returns the rationed Bonxie line due today for the bucket, if any. Each
// line owns one day of its cycle, fixed by the place, so a story never repeats
// within its cycle and different places hear it on different days.
func rareFor(b voiceBucket, f Forecast) (string, bool) {
	day := int(f.Current.Time.Unix() / 86400)
	for i, r := range bonxieRare[b] {
		h := fnv.New32a()
		_, _ = fmt.Fprintf(h, "%s|%d|%.1f,%.1f", b, i, f.Location.Lat, f.Location.Lon)
		if (day+int(h.Sum32()%uint32(r.every)))%r.every == 0 {
			return r.text, true
		}
	}
	return "", false
}

// voiceAdvice is the per-bucket closing recommendation, toned per level.
var voiceAdvice = map[voiceBucket]map[VoiceLevel]string{
	bucketStorm: {
		LevelBonxie: "Stay in until the thunder has been quiet for half an hour.",
		LevelPlain:  "Stay indoors until the lightning passes.",
	},
	bucketSnow: {
		LevelBonxie: "Slow down and leave room on the roads.",
		LevelPlain:  "Drive slowly and leave extra distance.",
	},
	bucketRain: {
		LevelBonxie: "Take the umbrella, or a hood you trust.",
		LevelPlain:  "Carry an umbrella through the day.",
	},
	bucketDrizzle: {
		LevelBonxie: "No need to change plans for it.",
		LevelPlain:  "A hood or cap will cover it.",
	},
	bucketFog: {
		LevelBonxie: "Low beams and an easy pace until it lifts.",
		LevelPlain:  "Allow extra travel time until it lifts.",
	},
	bucketHot: {
		LevelBonxie: "Water often, shade when you can, and check on anyone who struggles in heat.",
		LevelPlain:  "Hydrate often and take breaks in shade.",
	},
	bucketCold: {
		LevelBonxie: "Layer up and cover exposed skin.",
		LevelPlain:  "Layer up and cover exposed skin.",
	},
	bucketWind: {
		LevelBonxie: "Tie down anything loose outside.",
		LevelPlain:  "Secure anything that can blow away.",
	},
	bucketOvercast: {
		LevelBonxie: "Nothing up there to stop you.",
		LevelPlain:  "A steady day with no weather obstacles.",
	},
	bucketPartly: {
		LevelBonxie: "A good day for outside plans.",
		LevelPlain:  "Good conditions for outdoor plans.",
	},
	bucketClearDay: {
		LevelBonxie: "Sunscreen if you're out for long.",
		LevelPlain:  "Sunscreen if you are out for long.",
	},
	bucketClearNight: {
		LevelBonxie: "Worth a minute outside before bed.",
		LevelPlain:  "A good evening for a walk.",
	},
}

// briefingOpeners frames the day per level, filled with real numbers.
var briefingOpeners = map[VoiceLevel][]string{
	LevelBonxie: {
		"{low} to {high} today, {cond}.",
		"High of {high}, low of {low}, with {cond}.",
	},
	LevelPlain: {
		"Today runs from {low} up to {high} with {cond}.",
		"Expect {cond} with a high near {high} and a low around {low}.",
	},
}

// briefingRain phrases the rain chance per level when it matters. The chance
// covers the next twelve hours, and the lines say so, since today's whole-day
// chance can read differently.
var briefingRain = map[VoiceLevel]string{
	LevelBonxie: "{rain} chance of rain in the next twelve hours, so keep a jacket close.",
	LevelPlain:  "Rain chance in the next twelve hours is {rain}.",
}

// forecastContext returns one short factual clause about the shape of the week,
// or an empty string when nothing stands out. It reads daily highs in Celsius
// and precipitation probability, and reports the first matching pattern by
// priority: a heat streak, a week peak or valley, a day-to-day trend, then a
// wet stretch. The imperial flag governs unit conversion for any temperature in
// the returned text, though the current clauses carry none.
func forecastContext(f Forecast, imperial bool) string {
	_ = imperial
	if len(f.Daily) == 0 {
		return ""
	}

	// Heat streak: consecutive days from today at or above 32C.
	streak := 0
	for _, d := range f.Daily {
		if d.HighC >= 32 {
			streak++
			continue
		}
		break
	}
	if streak >= 3 {
		return fmt.Sprintf("That's %d straight in the heat.", streak)
	}

	// Week peak or valley over the first up-to-seven days.
	if len(f.Daily) >= 4 {
		span := f.Daily
		if len(span) > 7 {
			span = span[:7]
		}
		today := span[0].HighC
		isMax, isMin := true, true
		for _, d := range span[1:] {
			if d.HighC >= today {
				isMax = false
			}
			if d.HighC <= today {
				isMin = false
			}
		}
		if isMax {
			return "Today is the hottest of the week."
		}
		if isMin && today <= 5 {
			return "Today is the coldest of the stretch."
		}
	}

	// Trend from today to tomorrow.
	if len(f.Daily) >= 2 {
		delta := f.Daily[1].HighC - f.Daily[0].HighC
		if delta >= 3 {
			return "Warmer tomorrow."
		}
		if delta <= -3 {
			return "Cooler tomorrow."
		}
	}

	// Wet stretch among the next up-to-five days.
	wetSpan := f.Daily
	if len(wetSpan) > 5 {
		wetSpan = wetSpan[:5]
	}
	wet := 0
	for _, d := range wetSpan {
		if d.PrecipProb >= 50 {
			wet++
		}
	}
	if wet >= 3 {
		return fmt.Sprintf("A wet stretch ahead, %d of the next five.", wet)
	}

	return ""
}

// eventLine returns a short read on the weather at the user's next calendar
// event, or an empty string when there is no event or no hourly point falls
// close enough to its start. The read leads with the hazard, then temperature
// extremes, then a plain condition, so the listener hears what matters first.
func eventLine(f Forecast, opts VoiceOpts) string {
	if opts.EventTitle == "" || opts.EventEpoch == 0 {
		return ""
	}

	deg := func(c float64) string {
		if opts.Imperial {
			return fmt.Sprintf("%d°", int(math.Round(c*1.8+32)))
		}
		return fmt.Sprintf("%d°", int(math.Round(c)))
	}

	var (
		hour    HourlyPoint
		found   bool
		bestGap int64
	)
	for _, h := range f.Hourly {
		gap := h.Time.Unix() - opts.EventEpoch
		if gap < 0 {
			gap = -gap
		}
		if !found || gap < bestGap {
			hour, bestGap, found = h, gap, true
		}
	}
	if !found || bestGap > 5400 {
		return ""
	}

	temp := deg(hour.ApparentTempC)
	cond := strings.ToLower(hour.Condition)
	var read string
	switch {
	case strings.Contains(cond, "thunder"), strings.Contains(cond, "storm"):
		read = "storms likely, plan cover"
	case strings.Contains(cond, "rain"), strings.Contains(cond, "shower"),
		strings.Contains(cond, "drizzle"):
		read = "wet, bring cover"
	case strings.Contains(cond, "snow"), strings.Contains(cond, "sleet"),
		strings.Contains(cond, "ice"):
		read = "wintry, bundle up"
	case hour.ApparentTempC >= 33:
		read = fmt.Sprintf("hot, %s, water for it", temp)
	case hour.ApparentTempC <= 0:
		read = fmt.Sprintf("cold, %s, layer up", temp)
	default:
		read = fmt.Sprintf("%s, %s", condPhrase(hour.Condition), temp)
	}
	return fmt.Sprintf("%s, %s: %s.", opts.EventTitle, opts.EventWhen, read)
}

// Speak renders the built-in line and briefing for f at the given level.
func (v *TemplateVoicer) Speak(ctx context.Context, f Forecast, opts VoiceOpts) (Voice, error) {
	b := bucketFor(f)
	level := opts.Level
	if _, ok := voiceLines[b][level]; !ok {
		level = DefaultVoiceLevel
	}
	vals := voiceVals(f, opts.Imperial)

	seed := fmt.Sprintf("%s|%s|%s|%.1f,%.1f",
		b, level, f.Current.Time.Format("2006-01-02"), f.Location.Lat, f.Location.Lon)
	line := renderVoice(pickLine(voiceLines[b][level], seed), vals)
	if level == LevelBonxie {
		if rare, ok := rareFor(b, f); ok {
			line = renderVoice(rare, vals)
		}
	}

	var parts []string
	if ev := eventLine(f, opts); ev != "" {
		parts = append(parts, ev)
	}
	parts = append(parts, capitalize(renderVoice(pickLine(briefingOpeners[level], seed+"|open"), vals)))
	if insight := briefingInsight(f, opts); insight != "" {
		parts = append(parts, insight)
	}
	if rainAhead(f) >= 20 {
		parts = append(parts, renderVoice(briefingRain[level], vals))
	}
	if advice, ok := voiceAdvice[b][level]; ok {
		parts = append(parts, advice)
	}
	return Voice{Line: capitalize(line), Briefing: strings.Join(parts, " "), Art: artFor(b, f.Current.IsDay)}, nil
}

// artFor names the Bonxie illustration for a bucket. Storms get none, since
// the character sheet keeps her out of dangerous weather. Snow wears the cold
// weather cap and scarf. Buckets without their own picture yet fall back to
// the clear day or night one.
func artFor(b voiceBucket, isDay bool) string {
	switch b {
	case bucketStorm:
		return ""
	case bucketRain, bucketDrizzle:
		return "rain"
	case bucketSnow, bucketCold:
		return "cold"
	case bucketFog:
		return "fog"
	case bucketHot:
		return "hot"
	case bucketClearNight:
		return "night"
	}
	if isDay {
		return "clear"
	}
	return "night"
}

// HourArt names Bonxie's picture for one forecast hour by the rules her
// picture for now follows, empty for a storm. The caller says whether the
// hour falls in daylight, since it holds the day's sunrise and sunset.
func HourArt(h HourlyPoint, isDay bool) string {
	return artFor(bucketForWeather(h.Condition, h.PrecipMM, h.ApparentTempC, h.WindKph, h.WindGustKph, isDay), isDay)
}

// briefingInsight returns the one extra observation the briefing has room for:
// a change since yesterday's forecast, else a notebook fact, else the shape of
// the week. One at most keeps dull days short.
func briefingInsight(f Forecast, opts VoiceOpts) string {
	if opts.Previous != nil {
		if line := ChangeLine(ForecastChanges(*opts.Previous, f), opts.Imperial, sinceYesterday); line != "" {
			return line
		}
	}
	if fact := notebookFact(f, opts.History, opts.Imperial); fact != "" {
		return fact
	}
	return forecastContext(f, opts.Imperial)
}

// capitalize upper-cases the first letter of s, since a rendered placeholder can
// land at the start of a sentence.
func capitalize(s string) string {
	if s == "" {
		return s
	}
	return strings.ToUpper(s[:1]) + s[1:]
}

// pickLine chooses one line deterministically from a seed, so the voice is
// stable within a day and varies across days and places.
func pickLine(lines []string, seed string) string {
	if len(lines) == 0 {
		return ""
	}
	h := fnv.New32a()
	_, _ = h.Write([]byte(seed))
	return lines[int(h.Sum32())%len(lines)]
}

// voiceVals builds the placeholder values in the requested unit system.
func voiceVals(f Forecast, imperial bool) map[string]string {
	shown := func(c float64) int {
		if imperial {
			return int(math.Round(c*1.8 + 32))
		}
		return int(math.Round(c))
	}
	deg := func(c float64) string { return fmt.Sprintf("%d°", shown(c)) }
	speed := func(kph float64) string {
		if imperial {
			return fmt.Sprintf("%d mph", int(math.Round(kph*0.621371)))
		}
		return fmt.Sprintf("%d km/h", int(math.Round(kph)))
	}
	high, low := f.Current.TempC, f.Current.TempC
	if len(f.Daily) > 0 {
		high, low = f.Daily[0].HighC, f.Daily[0].LowC
	}
	rain := rainAhead(f)
	// trend names the high as a target only when it is still above the
	// temperature as shown, so a day already at its high does not head for it.
	trend := "as warm as it gets today"
	if shown(high) > shown(f.Current.TempC) {
		trend = "heading for " + deg(high)
	}
	return map[string]string{
		"{trend}": trend,
		"{temp}":  deg(f.Current.TempC),
		"{feels}": deg(f.Current.ApparentTempC),
		"{high}":  deg(high),
		"{low}":   deg(low),
		"{wind}":  speed(f.Current.WindKph),
		"{gust}":  speed(f.Current.WindGustKph),
		"{rain}":  fmt.Sprintf("%d%%", rain),
		"{cond}":  condPhrase(f.Current.Condition),
	}
}

// rainAheadWindow is how far past the observation rainAhead looks.
const rainAheadWindow = 12 * time.Hour

// rainAhead is the highest rain chance from the hour under way through the
// next twelve hours, so rain that already fell today does not set the
// warning. It falls back to today's chance when no hours cover that span.
func rainAhead(f Forecast) int {
	now := f.Current.Time
	best, found := 0, false
	for _, h := range f.Hourly {
		if !h.Time.Add(time.Hour).After(now) || !h.Time.Before(now.Add(rainAheadWindow)) {
			continue
		}
		found = true
		best = max(best, h.PrecipProb)
	}
	if found {
		return best
	}
	if len(f.Daily) > 0 {
		return f.Daily[0].PrecipProb
	}
	return 0
}

// condPhrase turns a condition name into a noun phrase that reads naturally in
// a sentence: "clear" becomes "clear skies", "thunderstorm" pluralizes, and
// precipitation names pass through.
func condPhrase(condition string) string {
	c := strings.ToLower(condition)
	switch {
	case strings.Contains(c, "skies"):
		return c
	case strings.Contains(c, "thunderstorm"):
		return strings.Replace(c, "thunderstorm", "thunderstorms", 1)
	case strings.Contains(c, "clear"), strings.Contains(c, "cloudy"), strings.Contains(c, "overcast"):
		return c + " skies"
	default:
		return c
	}
}

// renderVoice fills a template's placeholders from vals.
func renderVoice(tmpl string, vals map[string]string) string {
	pairs := make([]string, 0, len(vals)*2)
	for k, v := range vals {
		pairs = append(pairs, k, v)
	}
	return strings.NewReplacer(pairs...).Replace(tmpl)
}
