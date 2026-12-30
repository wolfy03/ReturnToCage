class_name CommandResult
extends RefCounted

var success: bool = false
var message: String = ""
var code: StringName = &""

static func make(ok: bool, reason_code: StringName = &"") -> CommandResult:
	var result := CommandResult.new()
	result.success = ok
	result.code = reason_code
	return result
