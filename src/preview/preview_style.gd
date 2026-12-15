class_name PreviewStyle
extends RefCounted
## Colors and contrast helpers for the preview chrome.
##
## The overlay is read from couch distance on a TV, so every text color used
## for HUD, log and source lines is kept at WCAG AA (4.5:1) or better against
## its worst-case background. The numbers are asserted in test_preview.gd.

const TEXT_HI := Color("#eef2ff")
const TEXT_MID := Color("#aab6cf")
const TEXT_LO := Color("#8d97b0")

## Chrome backgrounds.
const BAR_BG := Color("#0a0d16")
const DRAWER_BG := Color("#0b0f19")
const CONSOLE_BG := Color("#06080f")

## Source pane.
const LINE_NUMBER := Color("#7d89a3")
const SOURCE_TEXT := Color("#cdd5e6")


## WCAG relative luminance of an sRGB color.
static func relative_luminance(c: Color) -> float:
	var lr := _linear(c.r)
	var lg := _linear(c.g)
	var lb := _linear(c.b)
	return 0.2126 * lr + 0.7152 * lg + 0.0722 * lb


static func _linear(channel: float) -> float:
	if channel <= 0.04045:
		return channel / 12.92
	return pow((channel + 0.055) / 1.055, 2.4)


## WCAG contrast ratio between two opaque colors.
static func contrast_ratio(a: Color, b: Color) -> float:
	var la := relative_luminance(a)
	var lb := relative_luminance(b)
	return (maxf(la, lb) + 0.05) / (minf(la, lb) + 0.05)


## Worst-case bar background: the translucent bar over the brightest game
## frame (pure white), i.e. the least favorable contrast the HUD can face.
static func bar_bg_over(content: Color) -> Color:
	# The bars are drawn at 94% opacity over the game.
	return BAR_BG.lerp(content, 0.06)
