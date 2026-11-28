extends Node

const ADMIN_FONT_SCALE = 1.0

func get_scaled_font_size(base_size: int = 16) -> int:
	return int(base_size * ADMIN_FONT_SCALE)
	
func apply_scaled_font(control: Control, base_size: int = 16):
	"""Apply scaled font to a control node"""
	control.add_theme_font_size_override("font_size", get_scaled_font_size(base_size))
