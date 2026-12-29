shader_type spatial;
render_mode cull_disabled;

uniform float glow;

// MultiMesh colors arrive as sRGB. Match the editor's regular material in
// Compatibility and convert to linear light on the other rendering methods.
void vertex() {
    if (!OUTPUT_IS_SRGB) {
        vec3 rgb = COLOR.rgb;
        COLOR.rgb = mix(pow((rgb + 0.055) / 1.055, vec3(2.4)), rgb / 12.92,
                        lessThanEqual(rgb, vec3(0.04045)));
    }
}

void fragment() {
    ALBEDO = COLOR.rgb;
    ROUGHNESS = 0.78;
    EMISSION = COLOR.rgb * glow;
}
