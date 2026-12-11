extends GutTest


func test_an_export_missing_every_kernel_warns() -> void:
	assert_true(NativeKernels.is_fallback_in_export(true, 0))


func test_an_export_with_a_stale_library_warns() -> void:
	assert_true(NativeKernels.is_fallback_in_export(true, _all() - 1))


func test_an_export_with_every_kernel_is_quiet() -> void:
	assert_false(NativeKernels.is_fallback_in_export(true, _all()))


func test_an_editor_run_without_the_library_is_quiet() -> void:
	assert_false(NativeKernels.is_fallback_in_export(false, 0))


func test_the_title_card_has_its_warning_string() -> void:
	assert_ne(tr("BOOT_KERNEL_FALLBACK_WARNING"), "BOOT_KERNEL_FALLBACK_WARNING")


func _all() -> int:
	return NativeKernels.KERNEL_CLASSES.size()
