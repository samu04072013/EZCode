#include "lua_vm.h"

#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_float32_array.hpp>
#include <godot_cpp/variant/packed_float64_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/packed_int64_array.hpp>
#include <godot_cpp/variant/string_name.hpp>
#include <godot_cpp/variant/vector2.hpp>
#include <godot_cpp/variant/color.hpp>

#include <chrono>
#include <cstdlib>
#include <cstring>

using namespace godot;

// --------------------------------------------------------------------------
// Helpers
// --------------------------------------------------------------------------

LuaVM *LuaVM::_from_state(lua_State *p_L) {
	return *static_cast<LuaVM **>(lua_getextraspace(p_L));
}

uint64_t LuaVM::_now_usec() {
	using namespace std::chrono;
	return (uint64_t)duration_cast<microseconds>(steady_clock::now().time_since_epoch()).count();
}

// Pull the first "chunk:line:" prefix out of a Lua error string.
int LuaVM::_parse_error_line(const String &p_error) {
	int idx = p_error.find(":");
	while (idx >= 0) {
		int j = idx + 1;
		int line = 0;
		bool digits = false;
		while (j < p_error.length()) {
			char32_t c = p_error[j];
			if (c >= '0' && c <= '9') {
				line = line * 10 + (int)(c - '0');
				digits = true;
				j++;
			} else {
				break;
			}
		}
		if (digits && j < p_error.length() && p_error[j] == ':') {
			return line;
		}
		idx = p_error.find(":", idx + 1);
	}
	return 0;
}

void *LuaVM::_lua_alloc(void *p_ud, void *p_ptr, size_t p_osize, size_t p_nsize) {
	AllocState *a = static_cast<AllocState *>(p_ud);
	if (p_nsize == 0) {
		if (p_ptr) {
			a->used = a->used >= p_osize ? a->used - p_osize : 0;
			std::free(p_ptr);
		}
		return nullptr;
	}
	size_t base = p_ptr ? p_osize : 0;
	if (a->limit > 0) {
		size_t projected = a->used - (base <= a->used ? base : a->used) + p_nsize;
		if (projected > a->limit) {
			return nullptr; // Lua raises "not enough memory"
		}
	}
	void *np = std::realloc(p_ptr, p_nsize);
	if (np) {
		a->used = a->used - (base <= a->used ? base : a->used) + p_nsize;
	}
	return np;
}

void LuaVM::_budget_hook(lua_State *p_L, lua_Debug *p_ar) {
	(void)p_ar;
	LuaVM *vm = _from_state(p_L);
	if (!vm) {
		return;
	}
	vm->_instructions += HOOK_STEP;
	if (vm->_budget_remaining > HOOK_STEP) {
		vm->_budget_remaining -= HOOK_STEP;
	} else {
		vm->_budget_remaining = 0;
	}
	bool over = vm->_budget_remaining <= 0;
	if (!over && vm->_has_time_budget && _now_usec() > vm->_deadline_usec) {
		over = true;
	}
	if (over) {
		vm->_budget_hit = true;
		vm->_budget_hits++;
		luaL_where(p_L, 0);
		lua_pushfstring(p_L, "instruction budget exceeded (%d instructions)",
				(int)vm->_instruction_budget);
		lua_concat(p_L, 2);
		lua_error(p_L);
	}
}

int LuaVM::_lua_print(lua_State *p_L) {
	LuaVM *vm = _from_state(p_L);
	int n = lua_gettop(p_L);
	String line;
	for (int i = 1; i <= n; i++) {
		size_t len = 0;
		const char *s = luaL_tolstring(p_L, i, &len);
		if (i > 1) {
			line += "\t";
		}
		if (s) {
			line += String::utf8(s, (int64_t)len);
		}
		lua_pop(p_L, 1);
	}
	if (vm) {
		vm->_push_output(line);
	}
	return 0;
}

void LuaVM::_push_variant(lua_State *p_L, const Variant &p_value) {
	switch (p_value.get_type()) {
		case Variant::NIL:
			lua_pushnil(p_L);
			break;
		case Variant::BOOL:
			lua_pushboolean(p_L, (bool)p_value);
			break;
		case Variant::INT:
			lua_pushinteger(p_L, (lua_Integer)(int64_t)p_value);
			break;
		case Variant::FLOAT:
			lua_pushnumber(p_L, (lua_Number)(double)p_value);
			break;
		case Variant::STRING: {
			CharString cs = ((String)p_value).utf8();
			lua_pushlstring(p_L, cs.get_data(), (size_t)cs.length());
		} break;
		case Variant::STRING_NAME: {
			CharString cs = String((StringName)p_value).utf8();
			lua_pushlstring(p_L, cs.get_data(), (size_t)cs.length());
		} break;
		case Variant::NODE_PATH: {
			CharString cs = String((NodePath)p_value).utf8();
			lua_pushlstring(p_L, cs.get_data(), (size_t)cs.length());
		} break;
		case Variant::VECTOR2: {
			Vector2 v = p_value;
			lua_createtable(p_L, 0, 2);
			lua_pushnumber(p_L, v.x);
			lua_setfield(p_L, -2, "x");
			lua_pushnumber(p_L, v.y);
			lua_setfield(p_L, -2, "y");
		} break;
		case Variant::COLOR: {
			Color c = p_value;
			lua_createtable(p_L, 0, 4);
			lua_pushnumber(p_L, c.r);
			lua_setfield(p_L, -2, "r");
			lua_pushnumber(p_L, c.g);
			lua_setfield(p_L, -2, "g");
			lua_pushnumber(p_L, c.b);
			lua_setfield(p_L, -2, "b");
			lua_pushnumber(p_L, c.a);
			lua_setfield(p_L, -2, "a");
		} break;
		case Variant::ARRAY: {
			Array arr = p_value;
			int n = arr.size();
			lua_createtable(p_L, n, 0);
			for (int i = 0; i < n; i++) {
				_push_variant(p_L, arr[i]);
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::PACKED_STRING_ARRAY: {
			PackedStringArray arr = p_value;
			lua_createtable(p_L, arr.size(), 0);
			for (int64_t i = 0; i < arr.size(); i++) {
				CharString cs = arr[i].utf8();
				lua_pushlstring(p_L, cs.get_data(), (size_t)cs.length());
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::PACKED_INT32_ARRAY: {
			PackedInt32Array arr = p_value;
			lua_createtable(p_L, arr.size(), 0);
			for (int64_t i = 0; i < arr.size(); i++) {
				lua_pushinteger(p_L, arr[i]);
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::PACKED_INT64_ARRAY: {
			PackedInt64Array arr = p_value;
			lua_createtable(p_L, arr.size(), 0);
			for (int64_t i = 0; i < arr.size(); i++) {
				lua_pushinteger(p_L, arr[i]);
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::PACKED_FLOAT32_ARRAY: {
			PackedFloat32Array arr = p_value;
			lua_createtable(p_L, arr.size(), 0);
			for (int64_t i = 0; i < arr.size(); i++) {
				lua_pushnumber(p_L, arr[i]);
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::PACKED_FLOAT64_ARRAY: {
			PackedFloat64Array arr = p_value;
			lua_createtable(p_L, arr.size(), 0);
			for (int64_t i = 0; i < arr.size(); i++) {
				lua_pushnumber(p_L, arr[i]);
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::PACKED_BYTE_ARRAY: {
			PackedByteArray arr = p_value;
			lua_createtable(p_L, arr.size(), 0);
			for (int64_t i = 0; i < arr.size(); i++) {
				lua_pushinteger(p_L, arr[i]);
				lua_rawseti(p_L, -2, i + 1);
			}
		} break;
		case Variant::DICTIONARY: {
			Dictionary dict = p_value;
			lua_createtable(p_L, 0, dict.size());
			Array keys = dict.keys();
			for (int i = 0; i < keys.size(); i++) {
				Variant k = keys[i];
				_push_variant(p_L, k);
				_push_variant(p_L, dict[k]);
				lua_settable(p_L, -3);
			}
		} break;
		default:
			// Anything exotic crosses as its string form; keeps the ABI simple.
			{
				CharString cs = p_value.stringify().utf8();
				lua_pushlstring(p_L, cs.get_data(), (size_t)cs.length());
			}
			break;
	}
}

Variant LuaVM::_to_variant(lua_State *p_L, int p_index, int p_depth) {
	int idx = lua_absindex(p_L, p_index);
	switch (lua_type(p_L, idx)) {
		case LUA_TNIL:
			return Variant();
		case LUA_TBOOLEAN:
			return Variant((bool)lua_toboolean(p_L, idx));
		case LUA_TNUMBER: {
			if (lua_isinteger(p_L, idx)) {
				return Variant((int64_t)lua_tointeger(p_L, idx));
			}
			return Variant((double)lua_tonumber(p_L, idx));
		}
		case LUA_TSTRING: {
			size_t len = 0;
			const char *s = lua_tolstring(p_L, idx, &len);
			return Variant(String::utf8(s, (int64_t)len));
		}
		case LUA_TTABLE: {
			if (p_depth >= 8) {
				return Variant();
			}
			size_t n = lua_rawlen(p_L, idx);
			// Count keys to decide array vs. dictionary.
			int count = 0;
			lua_pushnil(p_L);
			while (lua_next(p_L, idx) != 0) {
				count++;
				lua_pop(p_L, 1);
			}
			if (n > 0 && (size_t)count == n) {
				Array arr;
				for (size_t i = 1; i <= n; i++) {
					lua_rawgeti(p_L, idx, (lua_Integer)i);
					arr.push_back(_to_variant(p_L, -1, p_depth + 1));
					lua_pop(p_L, 1);
				}
				return Variant(arr);
			}
			Dictionary dict;
			lua_pushnil(p_L);
			while (lua_next(p_L, idx) != 0) {
				Variant k = _to_variant(p_L, -2, p_depth + 1);
				Variant v = _to_variant(p_L, -1, p_depth + 1);
				if (k.get_type() == Variant::NIL) {
					k = Variant("nil");
				}
				dict[k] = v;
				lua_pop(p_L, 1);
			}
			return Variant(dict);
		}
		default:
			return Variant();
	}
}

int LuaVM::_callable_dispatch(lua_State *p_L) {
	LuaVM *vm = _from_state(p_L);
	if (!vm) {
		lua_pushnil(p_L);
		return 1;
	}
	int idx = (int)lua_tointeger(p_L, lua_upvalueindex(2));
	if (idx < 0 || idx >= (int)vm->_callables.size()) {
		lua_pushnil(p_L);
		return 1;
	}
	Callable cb = vm->_callables[idx];
	int n = lua_gettop(p_L);
	Array args;
	for (int i = 1; i <= n; i++) {
		args.push_back(_to_variant(p_L, i));
	}
	Variant ret;
	if (cb.is_valid()) {
		ret = cb.callv(args);
	}
	_push_variant(p_L, ret);
	return 1;
}

// --------------------------------------------------------------------------
// Lifecycle
// --------------------------------------------------------------------------

LuaVM::LuaVM() = default;

LuaVM::~LuaVM() {
	close();
}

bool LuaVM::create() {
	close();
	_alloc = AllocState();
	_L = lua_newstate(&LuaVM::_lua_alloc, &_alloc);
	if (!_L) {
		return false;
	}
	*static_cast<LuaVM **>(lua_getextraspace(_L)) = this;
	return true;
}

void LuaVM::close() {
	if (_L) {
		lua_close(_L);
		_L = nullptr;
	}
	_callables.clear();
	_output.clear();
	_output_truncated = false;
	_alloc = AllocState();
	_budget_remaining = 0;
	_has_time_budget = false;
}

bool LuaVM::is_open() const {
	return _L != nullptr;
}

bool LuaVM::open_sandboxed_libs() {
	if (!_L) {
		return false;
	}
	static const luaL_Reg libs[] = {
		{ "_G", luaopen_base },
		{ LUA_MATHLIBNAME, luaopen_math },
		{ LUA_STRLIBNAME, luaopen_string },
		{ LUA_TABLIBNAME, luaopen_table },
		{ LUA_UTF8LIBNAME, luaopen_utf8 },
		{ nullptr, nullptr }
	};
	for (const luaL_Reg *lib = libs; lib->func; lib++) {
		luaL_requiref(_L, lib->name, lib->func, 1);
		lua_pop(_L, 1);
	}
	// Deny anything that reaches the filesystem, the OS or the debug machinery.
	static const char *denied[] = {
		"dofile", "loadfile", "load", "require", "collectgarbage", "warn",
		nullptr
	};
	for (const char **name = denied; *name; name++) {
		lua_pushnil(_L);
		lua_setglobal(_L, *name);
	}
	// string.dump would let scripts smuggle precompiled bytecode.
	lua_getglobal(_L, LUA_STRLIBNAME);
	if (lua_istable(_L, -1)) {
		lua_pushnil(_L);
		lua_setfield(_L, -2, "dump");
	}
	lua_pop(_L, 1);
	// Route print into the output buffer.
	lua_pushcfunction(_L, &LuaVM::_lua_print);
	lua_setglobal(_L, "print");
	return true;
}

// --------------------------------------------------------------------------
// Globals
// --------------------------------------------------------------------------

void LuaVM::_install_callable(const String &p_name, const Callable &p_callable) {
	_callables.push_back(p_callable);
	int idx = (int)_callables.size() - 1;
	lua_pushlightuserdata(_L, this);
	lua_pushinteger(_L, idx);
	lua_pushcclosure(_L, &LuaVM::_callable_dispatch, 2);
	lua_setglobal(_L, p_name.utf8().get_data());
}

void LuaVM::set_global_callable(const String &p_name, const Callable &p_callable) {
	if (!_L) {
		return;
	}
	_install_callable(p_name, p_callable);
}

void LuaVM::set_global(const String &p_name, const Variant &p_value) {
	if (!_L) {
		return;
	}
	_push_variant(_L, p_value);
	lua_setglobal(_L, p_name.utf8().get_data());
}

Variant LuaVM::get_global(const String &p_name) {
	if (!_L) {
		return Variant();
	}
	lua_getglobal(_L, p_name.utf8().get_data());
	Variant v = _to_variant(_L, -1);
	lua_pop(_L, 1);
	return v;
}

// --------------------------------------------------------------------------
// Budget
// --------------------------------------------------------------------------

void LuaVM::_begin_budget(int64_t p_instructions, double p_time_ms) {
	if (!_L) {
		return;
	}
	_instruction_budget = p_instructions;
	_budget_remaining = p_instructions > 0 ? p_instructions : 0;
	_budget_hit = false;
	_has_time_budget = p_time_ms > 0.0;
	if (_has_time_budget) {
		_deadline_usec = _now_usec() + (uint64_t)(p_time_ms * 1000.0);
	}
	if (p_instructions > 0 || _has_time_budget) {
		lua_sethook(_L, &LuaVM::_budget_hook, LUA_MASKCOUNT, HOOK_STEP);
	} else {
		lua_sethook(_L, nullptr, 0, 0);
	}
}

void LuaVM::_end_budget() {
	if (_L) {
		lua_sethook(_L, nullptr, 0, 0);
	}
	_has_time_budget = false;
}

void LuaVM::set_budget(int64_t p_instructions, double p_time_ms) {
	_instruction_budget = p_instructions;
	_time_budget_ms = p_time_ms;
}

// --------------------------------------------------------------------------
// Output
// --------------------------------------------------------------------------

void LuaVM::_push_output(const String &p_line) {
	if ((int)_output.size() < _output_limit) {
		_output.push_back(p_line);
	} else if (!_output_truncated) {
		_output_truncated = true;
		_output.push_back("... output truncated ...");
	}
}

PackedStringArray LuaVM::drain_output() {
	PackedStringArray out;
	for (const String &line : _output) {
		out.push_back(line);
	}
	_output.clear();
	_output_truncated = false;
	return out;
}

void LuaVM::set_output_limit(int p_lines) {
	_output_limit = p_lines > 0 ? p_lines : 1;
}

// --------------------------------------------------------------------------
// Errors
// --------------------------------------------------------------------------

void LuaVM::_capture_error(Dictionary &r_result) {
	String err = "unknown error";
	if (lua_type(_L, -1) == LUA_TSTRING) {
		size_t len = 0;
		const char *s = lua_tolstring(_L, -1, &len);
		err = String::utf8(s, (int64_t)len);
	} else {
		// Non-string error object: stringify it for the UI.
		size_t len = 0;
		const char *s = luaL_tolstring(_L, -1, &len);
		if (s) {
			err = String::utf8(s, (int64_t)len);
		}
		lua_pop(_L, 1);
	}
	int line = _parse_error_line(err);
	CharString err_cs = err.utf8();
	luaL_traceback(_L, _L, err_cs.get_data(), 1);
	String traceback;
	if (lua_type(_L, -1) == LUA_TSTRING) {
		size_t len = 0;
		const char *s = lua_tolstring(_L, -1, &len);
		traceback = String::utf8(s, (int64_t)len);
	}
	lua_pop(_L, 1);

	r_result["error"] = err;
	r_result["line"] = line;
	r_result["traceback"] = traceback;
	r_result["budget_exceeded"] = _budget_hit;
}

// --------------------------------------------------------------------------
// Execution
// --------------------------------------------------------------------------

Dictionary LuaVM::run_source(const String &p_source, const String &p_script_name) {
	Dictionary result;
	result["ok"] = false;
	result["error"] = "";
	result["line"] = 0;
	result["traceback"] = "";
	result["budget_exceeded"] = false;
	if (!_L) {
		result["error"] = "Lua VM not created";
		return result;
	}
	int base = lua_gettop(_L);
	CharString src = p_source.utf8();
	String chunk_name = p_script_name.is_empty() ? String("main.lua") : p_script_name;
	if (chunk_name[0] != '@' && chunk_name[0] != '=') {
		chunk_name = "@" + chunk_name;
	}
	CharString name = chunk_name.utf8();

	_begin_budget(_instruction_budget, _time_budget_ms);
	uint64_t t0 = _now_usec();
	int status = luaL_loadbufferx(_L, src.get_data(), (size_t)src.length(), name.get_data(), "t");
	if (status == LUA_OK) {
		status = lua_pcall(_L, 0, LUA_MULTRET, 0);
	}
	_last_chunk_ms = (double)(_now_usec() - t0) / 1000.0;
	if (status != LUA_OK) {
		_capture_error(result);
	} else {
		result["ok"] = true;
	}
	lua_settop(_L, base);
	_end_budget();
	return result;
}

Dictionary LuaVM::call_function(const String &p_function_name, const Array &p_args) {
	Dictionary result;
	result["ok"] = false;
	result["error"] = "";
	result["line"] = 0;
	result["traceback"] = "";
	result["budget_exceeded"] = false;
	if (!_L) {
		result["error"] = "Lua VM not created";
		return result;
	}
	int base = lua_gettop(_L);
	CharString name = p_function_name.utf8();
	if (!lua_checkstack(_L, (int)p_args.size() + 8)) {
		result["error"] = "Lua stack exhausted";
		return result;
	}
	lua_getglobal(_L, name.get_data());
	if (!lua_isfunction(_L, -1)) {
		lua_settop(_L, base);
		result["error"] = "function '" + p_function_name + "' is not defined";
		return result;
	}
	for (int i = 0; i < p_args.size(); i++) {
		_push_variant(_L, p_args[i]);
	}
	_begin_budget(_instruction_budget, _time_budget_ms);
	uint64_t t0 = _now_usec();
	int status = lua_pcall(_L, p_args.size(), 1, 0);
	_last_chunk_ms = (double)(_now_usec() - t0) / 1000.0;
	if (status != LUA_OK) {
		_capture_error(result);
	} else {
		result["ok"] = true;
		result["result"] = _to_variant(_L, -1);
	}
	lua_settop(_L, base);
	_end_budget();
	return result;
}

bool LuaVM::has_function(const String &p_function_name) {
	if (!_L) {
		return false;
	}
	CharString name = p_function_name.utf8();
	lua_getglobal(_L, name.get_data());
	bool fn = lua_isfunction(_L, -1);
	lua_pop(_L, 1);
	return fn;
}

// --------------------------------------------------------------------------
// Metrics
// --------------------------------------------------------------------------

void LuaVM::set_memory_limit_kb(int64_t p_kb) {
	_alloc.limit = p_kb > 0 ? (size_t)p_kb * 1024 : 0;
}

int64_t LuaVM::memory_used_kb() const {
	return (int64_t)(_alloc.used / 1024);
}

void LuaVM::collect_garbage() {
	if (_L) {
		lua_gc(_L, LUA_GCCOLLECT, 0);
	}
}

Dictionary LuaVM::stats() {
	Dictionary d;
	d["open"] = _L != nullptr;
	if (_L) {
		int kb = lua_gc(_L, LUA_GCCOUNT, 0);
		int b = lua_gc(_L, LUA_GCCOUNTB, 0);
		d["memory_kb"] = (double)kb + (double)b / 1024.0;
	}
	d["allocated_kb"] = (int64_t)(_alloc.used / 1024);
	d["last_chunk_ms"] = _last_chunk_ms;
	d["instructions"] = _instructions;
	d["budget_hits"] = _budget_hits;
	d["budget"] = _instruction_budget;
	return d;
}

// --------------------------------------------------------------------------
// Binding
// --------------------------------------------------------------------------

void LuaVM::_bind_methods() {
	ClassDB::bind_method(D_METHOD("create"), &LuaVM::create);
	ClassDB::bind_method(D_METHOD("close"), &LuaVM::close);
	ClassDB::bind_method(D_METHOD("is_open"), &LuaVM::is_open);
	ClassDB::bind_method(D_METHOD("open_sandboxed_libs"), &LuaVM::open_sandboxed_libs);

	ClassDB::bind_method(D_METHOD("set_global_callable", "name", "callable"), &LuaVM::set_global_callable);
	ClassDB::bind_method(D_METHOD("set_global", "name", "value"), &LuaVM::set_global);
	ClassDB::bind_method(D_METHOD("get_global", "name"), &LuaVM::get_global);

	ClassDB::bind_method(D_METHOD("run_source", "source", "script_name"), &LuaVM::run_source, DEFVAL("main.lua"));
	ClassDB::bind_method(D_METHOD("call_function", "function_name", "args"), &LuaVM::call_function, DEFVAL(Array()));
	ClassDB::bind_method(D_METHOD("has_function", "function_name"), &LuaVM::has_function);

	ClassDB::bind_method(D_METHOD("drain_output"), &LuaVM::drain_output);

	ClassDB::bind_method(D_METHOD("set_budget", "instructions", "time_ms"), &LuaVM::set_budget, DEFVAL(0.0));
	ClassDB::bind_method(D_METHOD("set_output_limit", "lines"), &LuaVM::set_output_limit);
	ClassDB::bind_method(D_METHOD("set_memory_limit_kb", "kb"), &LuaVM::set_memory_limit_kb);
	ClassDB::bind_method(D_METHOD("memory_used_kb"), &LuaVM::memory_used_kb);

	ClassDB::bind_method(D_METHOD("stats"), &LuaVM::stats);
	ClassDB::bind_method(D_METHOD("collect_garbage"), &LuaVM::collect_garbage);
}
