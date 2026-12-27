#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace metal::raytracing;

float2 wetHash(float2 p) {
    float3 q = fract(p.xyx * float3(.1031f,.1030f,.0973f));
    q += dot(q, q.yzx + 33.33f);
    return fract((q.xx + q.yz)*q.zy);
}
float2 wetNoise(float2 p) {
    float2 f = fract(p), i = floor(p);
    f = f*f*(3.f-2.f*f);
    return mix(mix(wetHash(i),wetHash(i+float2(1,0)),f.x),
               mix(wetHash(i+float2(0,1)),wetHash(i+1.f),f.x),f.y);
}

// Each cell has a delayed, offset impact. The ring expands in world space.
float2 impact(float2 p, float t) {
    float2 seed = wetHash(floor(p));
    float age = fract(.89f*t + seed.y);
    float2 delta = fract(p)-(.33f+.34f*seed);
    float r = length(delta);
    float s = r - age*.47f;
    return delta/max(r,.008f) * sin(94.f*s)*exp(-270.f*s*s)
        * smoothstep(0.f,.07f,age) * (1.f-smoothstep(.1f,.68f,age));
}

kernel void streetRays(primitive_acceleration_structure scene [[buffer(0)]],
                       const device float4 *panels [[buffer(1)]],
                       constant float4 &viewTime [[buffer(2)]],
                       texture2d<half, access::write> bounce [[texture(0)]],
                       uint2 xy [[thread_position_in_grid]]) {
    float2 p = (float2(xy)+.5f)/float2(bounce.get_width(),bounce.get_height());
    p = (p-.5f)*float2(12,6);
    float2 large = wetNoise(p*float2(.97f,1.94f));
    float2 grit = wetNoise(p*float2(19,27)+7.6f)-.5f;
    float moisture = smoothstep(.19f,.81f,.69f*large.x+.31f*wetNoise(p*5.f).x+.12f*grit.x);
    float rough = .95f-.77f*moisture;
    float2 slope = rough*(.076f*grit+.021f*(large-.5f))
                 + .046f*impact(p*1.96f,viewTime.w)
                 + .014f*impact(p*3.88f+3.34f,viewTime.w+.31f);
    float3 n = normalize(float3(slope.x,1,slope.y));
    float3 origin = float3(p.x,.002f,p.y);
    float3 incoming = normalize(origin-viewTime.xyz);
    float3 outgoing = reflect(incoming,n);
    float3 color = 0;
    if (outgoing.y > 0) {
        ray r(origin, outgoing, .001f, 28.f);
        intersector<triangle_data> tracer;
        tracer.assume_geometry_type(geometry_type::triangle);
        tracer.force_opacity(forced_opacity::opaque);
        auto hit = tracer.intersect(r,scene);
        if (hit.type == intersection_type::triangle) {
            float4 panel = panels[hit.primitive_id>>1];
            float2 uv = hit.triangle_barycentric_coord;
            if ((hit.primitive_id&1u)!=0u) uv=1.f-uv;
            float2 border = min(uv,1.f-uv);
            float edge = min(border.x,border.y);
            float lamp = .78f;
            if (panel.w > .5f) {
                // Gaps between bulbs, parallel fluorescent tubes and sign trim.
                float rim = exp(-800.f*powr(abs(edge-.079f),2.f));
                float bands = smoothstep(.14f,.3f,abs(fract((panel.w>1.5f ? uv.y : uv.x)*6.f)-.5f));
                lamp = .22f + .6f*rim + .51f*bands*smoothstep(.08f,.19f,edge);
            }
            float f = .021f+.979f*powr(1.f-saturate(dot(-incoming,n)),5.f);
            float film = mix(.22f,.93f,moisture);
            color = max(panel.xyz,0.f)*lamp*f*film;
            color = (7.6f*color)/(1.f+5.6f*color);
        }
    }
    bounce.write(half4(half3(color),half(rough)),xy);
}

// A small reconstruction filter suppresses sparkling across subpixel flakes.
kernel void filterStreet(texture2d<half,access::read> bounce [[texture(0)]],
                         texture2d<half,access::write> map [[texture(1)]],
                         uint2 xy [[thread_position_in_grid]]) {
    uint2 hi = uint2(map.get_width()-1,map.get_height()-1);
    half4 c = bounce.read(xy);
    half3 sum = c.xyz*4.h;
    for (int i=-1;i<=1;++i) {
        for (int j=-1;j<=1;++j) {
            if (i==0 && j==0) continue;
            sum += bounce.read(uint2(clamp(int2(xy)+int2(i,j),int2(0),int2(hi)))).rgb;
        }
    }
    map.write(half4(mix(c.xyz,sum/12.h,.35h+.6h*c.w),1.h),xy);
}
