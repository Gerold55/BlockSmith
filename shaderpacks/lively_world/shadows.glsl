// lit: how much of the sun reaches this point, 0 (in shadow) to 1.
void shadows(inout vec3 sunColor, inout vec3 skyColor, inout float lit, vec3 pos) {
    float shadow = 1.0 - lit;
    lit = 1.0 - shadow * option_shade;                                    // how dark a shadow gets
    skyColor *= mix(vec3(1.0), vec3(0.78, 0.9, 1.28), shadow * option_cool);   // bluer where the sun isn't
    sunColor *= vec3(1.06, 1.0, 0.9);                                     // and warmer where it is
}
