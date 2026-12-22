package skua

import (
	"fmt"
	"slices"
	"time"
)

// Hourly rule thresholds. Each names the weather a rule needs in an hour.
const (
	// birdWindKph is the sustained wind at or above which small birds keep
	// low, and birdGustKph the gusts that do the same on a gusty day. Sustained
	// wind alone fired on 0 to 12 days a year in the replayed sample places,
	// and the gusts bring it to a few days a month.
	birdWindKph, birdGustKph = 30.0, 50.0
	// birdHeatC is the temperature at or above which birds go quiet.
	birdHeatC = 32.0
	// birdDryMM is the most rain an hour may hold and still count as dry.
	birdDryMM = 0.1
	// birdDryProb is the highest rain chance an hour may have and count as dry.
	birdDryProb = 40
	// birdDryWait is how soon after a rain a dry hour must come for the
	// feeding line rather than the steady rain line.
	birdDryWait = 3 * time.Hour
	// birdRainMaxHours is the longest a rain may run and still be read as one
	// that ends, rather than steady rain.
	birdRainMaxHours = 12
	// wingsFirstHour and wingsLastHour bound the hours, local, a butterfly
	// count is made in. The UK Butterfly Monitoring Scheme walks its
	// transects between about 10:45 and 15:45 (Pollard and Yates, 1993).
	wingsFirstHour, wingsLastHour = 10, 15
	// wingsWarmC is the temperature above which butterflies fly in any dry
	// weather, and wingsMildC the lowest at which they fly in good sun. Both
	// are the Butterfly Monitoring Scheme's counting conditions: 13 to 17 C
	// with at least 60 percent sun, or above 17 C unless it rains.
	wingsWarmC, wingsMildC = 17.0, 13.0
	// wingsWarmCloud is the most cloud a warm hour may have and still read as
	// bright, and wingsMildCloud the most a mild hour may have, about the
	// scheme's 60 percent sun.
	wingsWarmCloud, wingsMildCloud = 70, 40
	// stillKph is the most wind an hour may have and read as still. The
	// counting scheme stops at Beaufort 5, about 29 km/h, and the line says
	// still, so it sits well under that.
	stillKph = 20.0
	// baskMinC and baskMaxC bound the air a basking morning has. Reptile
	// surveys favor mild, sunny mornings of about 9 to 18 C (Froglife Advice
	// Sheet 10), and the top runs warmer for pond turtles in hot summers.
	baskMinC, baskMaxC = 10.0, 24.0
	// baskCloud is the most cloud a basking hour may have.
	baskCloud = 40
	// baskLastHour is the local hour basking mornings end.
	baskLastHour = 12
	// duskSpread is how far either side of sunset the dusk window reaches.
	// Deer, foxes, rabbits, badgers, and raccoon dogs are crepuscular, most
	// active around dawn and dusk.
	duskSpread = time.Hour
	// duskWindKph is the windiest evening the dusk note allows.
	duskWindKph = 25.0
)

// trait ties a higher taxon to the named rule its members tend to follow. A
// species matches through its ancestor ids, so a row for deer covers every
// deer.
type trait struct {
	// TaxonID is the iNaturalist taxon the row covers.
	TaxonID int
	// Group is the key of the wildlife group the taxon sits in.
	Group string
	// Noun is the plural name the note uses for the taxon.
	Noun string
	// Rule is the kind of the note rule the taxon follows.
	Rule string
}

// traits is the hand-kept trait table. A species with no row gets no note, so
// the gray squirrel, the most reported mammal in two of the three test cities,
// never makes a dusk line true or false. There is no row for frogs after rain,
// since the reports did not bear it out, and none for bats.
var traits = []trait{ //nolint:gochecknoglobals // Fixed table.
	{TaxonID: inatBirdTaxon, Group: "birds", Noun: "birds", Rule: "rain"},
	{TaxonID: inatBirdTaxon, Group: "birds", Noun: "birds", Rule: "wind"},
	{TaxonID: inatBirdTaxon, Group: "birds", Noun: "birds", Rule: "cold"},
	{TaxonID: inatBirdTaxon, Group: "birds", Noun: "birds", Rule: "heat"},
	{TaxonID: inatBirdTaxon, Group: "birds", Noun: "birds", Rule: "migration"},
	{TaxonID: inatBirdTaxon, Group: "birds", Noun: "birds", Rule: "chorus"},
	{TaxonID: 47224, Group: "butterflies", Noun: "butterflies", Rule: "wings"},
	{TaxonID: 47792, Group: "dragonflies", Noun: "dragonflies", Rule: "wings"},
	{TaxonID: 39532, Group: "reptiles", Noun: "turtles", Rule: "bask"},
	{TaxonID: 85552, Group: "reptiles", Noun: "lizards", Rule: "bask"},
	{TaxonID: 42158, Group: "mammals", Noun: "deer", Rule: "dusk"},
	{TaxonID: 42054, Group: "mammals", Noun: "foxes", Rule: "dusk"},
	{TaxonID: 42075, Group: "mammals", Noun: "foxes", Rule: "dusk"},
	{TaxonID: 43095, Group: "mammals", Noun: "rabbits and hares", Rule: "dusk"},
	{TaxonID: 41840, Group: "mammals", Noun: "badgers", Rule: "dusk"},
	{TaxonID: 42098, Group: "mammals", Noun: "raccoon dogs", Rule: "dusk"},
}

// rainNote marks a steady rain. When a dry hour follows soon after, the note
// runs to that hour and says birds tend to feed then, and otherwise it points
// to cover. A spell with any snow, sleet, or ice in it gets no note, since what
// birds do after rain says nothing about those.
func rainNote(c noteCtx) []FieldNote {
	return eachRun(c, 2, func(h hourCtx) bool { return h.PrecipMM >= rainRateMM },
		func(run, after []hourCtx) FieldNote {
			if slices.ContainsFunc(c.spell(run), hourCtx.frozen) {
				return FieldNote{}
			}
			end := run[len(run)-1].Time.Add(time.Hour)
			for _, h := range after {
				if h.Time.Sub(end) >= birdDryWait || len(run) > birdRainMaxHours {
					break
				}
				if h.dry() {
					return FieldNote{
						Title: "Birds after the rain",
						Text: fmt.Sprintf("Rain until %s. Birds tend to come out to feed in the first dry hour "+
							"after it.", clock(h.Time, c.zone)),
						Start: run[0].Time,
						End:   h.Time.Add(time.Hour),
					}
				}
			}
			return runNote("Birds in the rain", "Birds sit tight in steady rain. "+
				"Look under thick cover and along sheltered edges.", run)
		})
}

// windNote marks daylight hours of strong wind.
func windNote(c noteCtx) []FieldNote {
	return eachRun(c, 2, func(h hourCtx) bool {
		return h.daylight() && (h.WindKph >= birdWindKph || h.WindGustKph >= birdGustKph)
	},
		func(run, _ []hourCtx) FieldNote {
			return runNote("Birds in the wind", fmt.Sprintf("Windy %s. Wind keeps small birds low, so look on "+
				"the sheltered side of hedges and tree lines.", span(run, c.zone)), run)
		})
}

// coldNote marks daylight hours below freezing.
func coldNote(c noteCtx) []FieldNote {
	return eachRun(c, 2, func(h hourCtx) bool { return h.daylight() && h.TempC <= freezeC },
		func(run, _ []hourCtx) FieldNote {
			return runNote("Birds in the cold", fmt.Sprintf("Below freezing %s. In a freeze, open water and "+
				"feeders draw the most birds, and fresh water helps them most.", span(run, c.zone)), run)
		})
}

// heatNote marks daylight hours of real heat.
func heatNote(c noteCtx) []FieldNote {
	return eachRun(c, 1, func(h hourCtx) bool { return h.daylight() && h.TempC >= birdHeatC },
		func(run, _ []hourCtx) FieldNote {
			return runNote("Birds in the heat", fmt.Sprintf("Hot %s. Birds go quiet in the heat of the day. "+
				"The first two hours after sunrise are the busy ones, and water draws them at dusk.",
				span(run, c.zone)), run)
		})
}

// wingsNote marks warm, bright, still middays, when butterflies and
// dragonflies are on the wing.
func wingsNote(c noteCtx) []FieldNote {
	return eachRun(c, 2, wingsHour, func(run, _ []hourCtx) FieldNote {
		return runNote("On the wing", fmt.Sprintf("Warm, bright, and still %s. %s tend to be on the wing "+
			"in weather like this, and a sunny, sheltered edge is a fine place to watch.",
			span(run, c.zone), c.nouns), run)
	})
}

// wingsHour reports whether an hour meets the butterfly counting conditions.
func wingsHour(h hourCtx) bool {
	if !h.daylight() || !h.dry() || h.WindKph >= stillKph {
		return false
	}
	if hour := h.Local.Hour(); hour < wingsFirstHour || hour > wingsLastHour {
		return false
	}
	return (h.TempC >= wingsWarmC && h.CloudCover <= wingsWarmCloud) ||
		(h.TempC >= wingsMildC && h.CloudCover <= wingsMildCloud)
}

// baskNote marks mild, sunny mornings, when turtles and lizards bask.
func baskNote(c noteCtx) []FieldNote {
	return eachRun(c, 2, baskHour, func(run, _ []hourCtx) FieldNote {
		return runNote("Basking weather", fmt.Sprintf("Mild sun %s. %s often bask on mornings like this. "+
			"Sunny logs and banks are worth a look, from a respectful distance.", span(run, c.zone), c.nouns), run)
	})
}

// baskHour reports whether an hour is a mild, sunny, calm morning hour after
// the sun has had an hour to warm things.
func baskHour(h hourCtx) bool {
	if h.Sunrise.IsZero() || h.Time.Before(h.Sunrise.Add(time.Hour)) || h.Local.Hour() >= baskLastHour {
		return false
	}
	return h.dry() && h.WindKph < stillKph && h.CloudCover <= baskCloud &&
		h.TempC >= baskMinC && h.TempC <= baskMaxC
}

// duskNote marks calm, dry evenings around sunset, when crepuscular mammals
// come out.
func duskNote(c noteCtx) []FieldNote {
	return eachRun(c, 2, duskHour, func(run, _ []hourCtx) FieldNote {
		return runNote("Dusk watch", fmt.Sprintf("A calm, dry evening, with sunset at %s. %s tend to step "+
			"out around dusk. Watch quietly, and give them room.", clock(run[0].Sunset, c.zone), c.nouns), run)
	})
}

// duskHour reports whether an hour touches the hour either side of sunset and
// is dry and calm.
func duskHour(h hourCtx) bool {
	if h.Sunset.IsZero() {
		return false
	}
	if !h.Time.Add(time.Hour).After(h.Sunset.Add(-duskSpread)) || !h.Time.Before(h.Sunset.Add(duskSpread)) {
		return false
	}
	return h.dry() && h.WindKph < duskWindKph
}
