extends TestCase
## Foundation tests: shared data model and theme.


func test_demo_project_has_entry_script() -> void:
	var p := ProjectData.new_demo()
	assert_true(p.scripts.has(p.entry_script))
	assert_true(String(p.scripts[p.entry_script]).length() > 0)


func test_project_data_roundtrip() -> void:
	var p := ProjectData.new_demo()
	var q := ProjectData.new()
	var err := q.from_dict(p.to_dict())
	assert_eq(err, OK)
	assert_eq(q.project_name, p.project_name)
	assert_eq(q.scripts["main.lua"], p.scripts["main.lua"])
	assert_eq(q.sprites["ball"]["frames"].size(), p.sprites["ball"]["frames"].size())
	assert_eq(q.sprites["ball"]["frames"][0]["pixels"], p.sprites["ball"]["frames"][0]["pixels"])
	assert_eq(q.sounds["blip"]["channels"].size(), p.sounds["blip"]["channels"].size())
	assert_eq(q.graphs["on_start"]["nodes"].size(), p.graphs["on_start"]["nodes"].size())
	var pos: Vector2 = q.graphs["on_start"]["nodes"][0]["pos"]
	assert_true(pos is Vector2)
	assert_gt(pos.x + pos.y, 0.0)


func test_project_data_rejects_garbage() -> void:
	var p := ProjectData.new()
	var err := p.from_dict({"nope": true})
	assert_eq(err, ERR_INVALID_DATA)


func test_theme_builds() -> void:
	var t := ThemeFactory.build()
	assert_not_null(t)
	assert_true(t.has_stylebox("normal", "Button"))
	assert_true(t.has_stylebox("panel", "PanelContainer"))
	assert_true(t.has_stylebox("normal", "CodeEdit"))


func test_project_io_projects_root() -> void:
	var io := ProjectIO.new()
	assert_true(io.projects_root() != "")
	var path := io.default_save_path(ProjectData.new_demo())
	assert_true(path.ends_with(".ezp"))
