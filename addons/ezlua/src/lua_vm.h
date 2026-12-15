#ifndef EZLUA_LUA_VM_H
#define EZLUA_LUA_VM_H

#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/callable.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_string_array.hpp>
#include <godot_cpp/variant/string.hpp>
#include <godot_cpp/variant/variant.hpp>

#include <cstdint>
#include <vector>

extern "C" {
#include <lua.h>
#include <lauxlib.h>
#include <lualib.h>
}

namespace godot {

/// Embedded, sandboxed Lua 5.4 VM for EZCode.
///
/// One LuaVM owns one lua_State. All calls happen on the main thread.
/// Output produced by Lua `print` is buffered and drained by the host,
/// and every chunk / function call runs under an instruction + time
/// budget enforced with a Lua count hook, so runaway user scripts can
/// never freeze the editor.
class LuaVM : public RefCounted {
	GDCLASS(LuaVM, RefCounted)

	struct AllocState {
		size_t used = 0;
		size_t limit = 0;
	};

	lua_State *_L = nullptr;
	AllocState _alloc;

	std::vector<Callable> _callables;
	std::vector<String> _output;
	bool _output_truncated = false;
	int _output_limit = 2000;

	// Budget / hook state.
	int64_t _instruction_budget = 1000000;
	double _time_budget_ms = 0.0;
	int64_t _budget_remaining = 0;
	int64_t _instructions = 0;
	int64_t _budget_hits = 0;
	bool _budget_hit = false;
	bool _has_time_budget = false;
	uint64_t _deadline_usec = 0;
	static const int HOOK_STEP = 1000;

	// Metrics.
	double _last_chunk_ms = 0.0;

	static LuaVM *_from_state(lua_State *p_L);
	static uint64_t _now_usec();
	static int _parse_error_line(const String &p_error);

	static void *_lua_alloc(void *p_ud, void *p_ptr, size_t p_osize, size_t p_nsize);
	static void _budget_hook(lua_State *p_L, lua_Debug *p_ar);
	static int _lua_print(lua_State *p_L);
	static int _callable_dispatch(lua_State *p_L);

	static void _push_variant(lua_State *p_L, const Variant &p_value);
	static Variant _to_variant(lua_State *p_L, int p_index, int p_depth = 0);

	void _begin_budget(int64_t p_instructions, double p_time_ms);
	void _end_budget();
	void _capture_error(Dictionary &r_result);
	void _push_output(const String &p_line);
	void _install_callable(const String &p_name, const Callable &p_callable);

protected:
	static void _bind_methods();

public:
	LuaVM();
	~LuaVM();

	bool create();
	void close();
	bool is_open() const;

	bool open_sandboxed_libs();

	void set_global_callable(const String &p_name, const Callable &p_callable);
	void set_global(const String &p_name, const Variant &p_value);
	Variant get_global(const String &p_name);

	Dictionary run_source(const String &p_source, const String &p_script_name = "main.lua");
	Dictionary call_function(const String &p_function_name, const Array &p_args = Array());
	bool has_function(const String &p_function_name);

	PackedStringArray drain_output();

	void set_budget(int64_t p_instructions, double p_time_ms = 0.0);
	void set_output_limit(int p_lines);
	void set_memory_limit_kb(int64_t p_kb);
	int64_t memory_used_kb() const;

	Dictionary stats();
	void collect_garbage();
};

} // namespace godot

#endif // EZLUA_LUA_VM_H
