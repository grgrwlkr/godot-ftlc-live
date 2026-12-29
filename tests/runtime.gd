extends SceneTree
## Integration test. Only edit sources in tests/run.sh's private copy.
const Runtime := preload("res://addons/ftlc_live/runtime.gd")
var host := Runtime.new()
var failures: Array[String] = []
var count := 0
var src := ""
var header := ""
var result := -1.0
var checks := 0


func _initialize() -> void:
	call_deferred("_run")


func check(ok: bool, context: String) -> void:
	if not ok:
		printerr("FAIL: ", context, " ", failures)
		host.stop()
		quit(1)
		assert(ok, context)
	checks += 1


func write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "write fixture")
	file.store_string(text)
	file.close()


func until(predicate: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 7000
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		host.poll()
		await process_frame
	check(predicate.call(), "timed out")


func step(value: int, expected: int) -> void:
	result = -1
	check(host.submit(str(value)), "accept one input")
	check(not host.submit(str(value)), "reject overlapping input")
	await until(func(): return result >= 0)
	check(result == expected, "state and input are applied once")


func decode(raw: String) -> Variant:
	return raw.to_int() if raw.is_valid_int() and raw.to_int() >= 0 else null


func gone(pid: int) -> bool:
	# Godot forgets killed children. Asking it about that PID logs an error.
	return OS.execute("/bin/ps", ["-p", str(pid), "-o", "pid="]) == 1


func _run() -> void:
	var path := ProjectSettings.globalize_path("res://").trim_suffix("/")
	check(path == OS.get_environment("FTLC_TEST_SANDBOX"), "disposable project")
	root.add_child(host)
	host.failed.connect(func(_stage: String, why: String): failures.append(why))
	host.activated.connect(func(): count += 1)
	host.reply.connect(func(v): result = v)
	src = path.path_join("tick.cpp")
	header = path.path_join("step size.h")
	var code := (
		'#include <ftlc_tick.hpp>\n#include "step size.h"\n#include <cstdlib>\n'
		+ "int tick(const char *s, char *out, int size) {\n"
		+ '    return std::snprintf(out, size, "%d", std::atoi(s) + delta); }\n'
		+ "int main() { return ftlc::run_steps(tick); }\n"
	)
	write(src, code)
	write(header, "constexpr int delta = 1;\n")
	check(not host.submit("0"), "inactive")
	host.start_source(src, "0", decode)
	await until(func(): return count == 1)
	var pid := host.child_pid()
	check(pid > 0 and OS.is_process_running(pid), "native process")
	check(not host.submit("1\n2") and not host.submit("x".repeat(4096)), "request bounds")
	await step(40, 41)
	write(header, "constexpr int delta = ;\n")
	await until(func(): return failures.size() == 1)
	check(host.child_pid() == pid, "preserve native process on compiler error")
	await step(41, 42)
	write(header, "constexpr int delta = -9;\n")
	await until(func(): return failures.size() == 2)
	check(host.child_pid() == pid, "bad probe does not replace working build")
	await step(42, 43)
	write(header, "constexpr int delta = 7;\n")
	await until(func(): return count == 2)
	check(host.child_pid() != pid, "switch at a request boundary")
	await step(43, 50)
	check(gone(pid), "retire previous child after first accepted step")
	pid = host.child_pid()
	write(src, code.replace("std::atoi(s) + delta", "*s == '0' ? 1 : -1"))
	await until(func(): return count == 3)
	await step(50, 57)
	check(
		failures.size() == 3 and host.child_pid() == pid,
		"retry rejected first step on the last good build"
	)
	host.timeout_ms = 750
	write(src, "int main(){ for (;;) {} }\n")
	await until(func(): return failures.size() == 4)
	await step(50, 57)
	write(src, code)
	await until(func(): return count == 4)
	pid = host.child_pid()
	host.stop()
	check(gone(pid) and not host.submit("1"), "stop")
	var fixture := OS.get_environment("FTLC_FIXTURES").path_join("motion")
	host.start_executable(
		fixture, "0 0.5", func(s): return s.to_float() if s.is_valid_float() else null
	)
	await until(func(): return count == 5)
	result = -1
	check(host.submit("0.5 0.5"), "prebuilt request")
	await until(func(): return result >= 0)
	check(is_equal_approx(result, 1.5), "prebuilt reply")
	pid = host.child_pid()
	root.remove_child(host)
	check(gone(pid), "leaving tree stops worker")
	host.free()
	print("PASS runtime ", checks, " checks")
	quit()
