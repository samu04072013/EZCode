extends Control
## Small one-cycle waveform preview used by the sound editor's right panel.

const SynthScript := preload("res://src/assets/sound_editor/chiptune_synth.gd")

var wave := "square"
var color := ThemeFactory.MINT
var active := false

var _phase := 0.0
var _font: Font = null


func _ready() -> void:
	custom_minimum_size = Vector2(0, 56)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_process(true)


func _process(delta: float) -> void:
	if active:
		_phase = fposmod(_phase + delta * 0.7, 1.0)
		queue_redraw()


func set_wave(w: String, c: Color, animating: bool) -> void:
	var changed := w != wave or c != color
	wave = w
	color = c
	active = animating
	if changed:
		queue_redraw()


func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect, ThemeFactory.BG_DEEP)
	draw_rect(rect, ThemeFactory.LINE, false, 1.0)
	var mid := size.y * 0.5
	draw_line(Vector2(4, mid), Vector2(size.x - 4, mid), Color(ThemeFactory.LINE, 0.7), 1)
	for i in range(1, 4):
		var x := size.x * float(i) / 4.0
		draw_line(Vector2(x, 4), Vector2(x, size.y - 4), Color(ThemeFactory.LINE, 0.35), 1)

	var pts := PackedVector2Array()
	var amp := size.y * 0.38
	var w := maxf(size.x - 8.0, 2.0)
	var x := 0.0
	while x <= w:
		var t := x / w
		var v: float = SynthScript.wave_value(wave, t + _phase)
		pts.append(Vector2(4 + x, mid - v * amp))
		x += 2.0
	if pts.size() >= 2:
		draw_polyline(pts, color, 2.0, true)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()
