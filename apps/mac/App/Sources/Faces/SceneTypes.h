#pragma once
#include <metal_stdlib>
using namespace metal;

namespace face {
struct Frame {
    float4 display, stats, flags, style, light;
};
struct Quad {
    // tint.rgb is the session color. tint.w holds its active child count.
    float4 rect, tag, motion, tint, detail, marker;
};
struct Vertex {
    float4 position [[position]];
    float2 point;
    uint index [[flat]];
};
using Tex = texture2d<float>;
constexpr sampler sampleLinear(address::clamp_to_edge, filter::linear, mip_filter::linear);
constexpr sampler samplePoint(address::clamp_to_edge, filter::nearest);
constant float pi = 3.14159265359;
constant float tau = 6.28318530718;

inline float sq(float x) { return x*x; }
inline float sq(float2 v) { return dot(v,v); }
inline float2 rot(float2 p, float a) { return float2(p.x*cos(a)-p.y*sin(a),p.y*cos(a)+p.x*sin(a)); }
inline float hash(float2 p) {
    float3 v = fract(p.xyx * float3(.1031, .11369, .13787));
    v += dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
inline float2 hash2(float2 p) {
    float3 v = fract(p.xyx * float3(.1031, .1030, .0973));
    v += dot(v,v.yzx+33.33);
    return fract((v.xx+v.yz)*v.zy);
}
inline float noise(float2 p) {
    float2 i = floor(p), u = fract(p);
    u *= u*(3.-2.*u);
    return mix(mix(hash(i),hash(i+float2(1,0)),u.x),mix(hash(i+float2(0,1)),hash(i+1.),u.x),u.y);
}
inline float grain(float2 p) { return (hash(p)-.5); }
inline float rect(float2 p, float2 b, float r=0.) {
    float2 d=abs(p)-b+r;
    return length(max(d,0.))+min(0.,max(d.x,d.y))-r;
}
inline float segment(float2 p,float2 a,float2 b) {
    float2 dir=b-a;
    return length(p-a-dir*saturate(dot(p-a,dir)/max(.00001,dot(dir,dir))));
}
inline float coverage(float d,float w=.75) {return 1.-smoothstep(-w,w,d);}
inline float fall(float r,float v) {return exp2(-sq(v/r));}
inline float glow(float2 p,float r) {return exp2(-sq(p)/(r*r));}
inline float4 solid(float3 c,float a=1.) {return float4(c*a,a);}
inline void over(thread float4 &c,float4 layer) {c=layer+c*(1.-layer.a);}
inline void ink(thread float4 &c,float3 color,float a) {over(c,solid(color,saturate(a)));}
inline void box(thread float4 &c,float2 p,float2 b,float r,float3 pigment,float alpha=1.) {
    ink(c,pigment,alpha*coverage(rect(p,b,r)));
}
inline void disc(thread float4 &c,float2 p,float r,float3 pigment,float alpha=1.) {
    ink(c,pigment,alpha*coverage(length(p)-r));
}
inline float3 signal(Quad a) {
    return a.tag.z==1 ? float3(1,.74,.38) : a.tag.z==2 ? float3(.48,1,.74) :
           a.tag.z==3 ? float3(1,.27,.24) : a.tint.rgb;
}
inline float stamp(float2 p,Quad a) {
    if(a.tag.z==1) return coverage(rect(float2(abs(p.x)-3,p.y),float2(1.45,5.5),.6),.52);
    if(a.tag.z==2) return coverage(min(segment(p,{-5,0},{-1,4}),segment(p,{-1,4},{6,-4}))-1.55,.55);
    if(a.tag.z==3) return coverage(min(rect(p+float2(0,2),float2(1.45,4),1.),length(p-float2(0,5))-1.6),.6);
    return coverage(length(p)-3.5);
}
// The atlas contains premultiplied pixels. Sample only the interior of each strip.
inline float4 decal(Tex atlas, float2 p, float2 extent, float2 center, float2 source) {
    float2 uv=p/extent;
    float2 st=(center+uv*source)/float2(1536,atlas.get_height());
    if(any(abs(uv)>.5)) return float4(0);
    return atlas.sample(sampleLinear,st,level(max(0.,log2(source.x/extent.x)-1.)));
}
inline float4 mark(Tex atlas,Quad a,float2 p,float diameter) {
    return decal(atlas,p,float2(diameter*1.154),float2(128,a.tag.y*256+128),float2(240));
}
// A split terminal for each child, inside the parent's screen on Desk and Night Shift.
inline void childPanes(thread float4 &c,float2 p,float2 b,Quad a,Tex atlas) {
    if(any(abs(p)>b))return;
    int n=min(4,int(a.tint.w));
    int rows=n>2?2:1;
    int row=clamp(int((p.y/b.y+1.)*.5*rows),0,rows-1);
    int cols=min(2,n-row*2);
    float2 cells=float2(cols,rows);
    float2 cell=(p/b+1.)*.5*cells;
    int i=row*2+int(cell.x);
    float2 size=b/cells;
    float2 q=(fract(cell)*2.-1.)*size;
    float h=min(size.x,size.y);
    float3 tint=mix(a.tint.rgb,float3(1.),.32);
    box(c,q,size-1.7,3.,tint,.54);
    box(c,q,size-2.8,2.2,float3(.031,.046,.084));
    over(c,mark(atlas,a,q+float2(size.x*.46,0),h*.82));
    float2 bar=q-float2(.05*size.x,0.);
    for(int j=-1;j<=1;j++) {
        float len=size.x*(.41+.19*sin(a.motion.x*3.+i*4.+j*2.));
        box(c,bar-float2(len*.5,j*h*.24),float2(len*.5,max(.73,.048*h)),.65,tint,j==0?.98:.68);
    }
}
inline float4 title(Tex atlas,Quad a,float2 p,float width,int line=0) {
    float cy=line==0?44.:line==1?128.:212.;
    float h=line==1?80.:88.;
    return decal(atlas,p,float2(width,width*h/576.),float2(544,a.tag.y*256+cy),float2(576,h));
}
inline float4 badge(float2 p,Quad a,Frame f,Tex atlas) {
    float4 c=0.;
    float3 tint=signal(a);
    if(abs(p.x)>91. || abs(p.y)>34.)return c;
    float2 z=p+(f.flags.x>0?float2(42,0):float2(0));
    float r=length(z);
    float3 dark=float3(.008,.106,.134);
    if(f.flags.x>0.) {
        float2 point=p-float2(19,0);
        ink(c,dark,.76*glow(point*float2(.32,1.),20.)*(1.-smoothstep(69.,91.,abs(p.x))));
        ink(c,dark,.91*title(atlas,a,point-float2(0,1.4),126.).a);
        over(c,title(atlas,a,point,126.));
    }
    ink(c,dark,.4*glow(z-float2(1,4),31.));
    disc(c,z,23.,dark,.53);
    ink(c,float3(.98,1,.94),(.32+.66*saturate(-z.y/25.))*coverage(abs(r-23.)-.65));
    ink(c,float3(1),.94*glow(z+float2(14,15),2.));
    over(c,mark(atlas,a,z,37.));
    if(a.tag.z>0.) {
        z-=float2(17,16);
        disc(c,z,9.,dark);
        ink(c,tint,stamp(z*1.14,a));
    } else {
        float arc=saturate(1.-abs(atan2(z.y,z.x)-1.57)/1.13);
        ink(c,tint,arc*coverage(abs(r-23.)-1.4));
    }
    return c;
}
inline float4 overflowTag(float2 p, Tex atlas) {
    float4 c=solid(float3(.02,.03,.06),.8*coverage(rect(p,float2(78,23),23.)));
    over(c,decal(atlas,p,float2(159,24.3),float2(768,1580),float2(576,88)));
    return c;
}
inline float2 coverUV(float2 p, Frame f) {
    return .5+p/(float2(1600,1000)*max(f.display.x/1600., f.display.y*.001));
}
inline float2 stageUV(float2 p) { return clamp(p / float2(2000.,1000.)+.5,0.,1.); }
inline float shoulder(float2 p) {return exp(-max(0.,abs(p.x)-990.)*.013-max(0.,abs(p.y)-490.)*.01);}
inline float digitField(float2 p,int numeral) {
    const int segments[10]={119,36,93,109,46,107,123,37,127,111};
    int bits=segments[clamp(numeral,0,9)];
    float d=20.;
    for(int i=0;i<7;i++) {
        if((bits&(1<<i))==0) continue;
        bool vertical=(i%3)!=0;
        float2 center=vertical?float2(i%3==1?-4:4,i<3?-4:4):float2(0,i==0?-8:i==3?0:8);
        float2 offset=abs(p-center);
        d=min(d,max((vertical?offset.x:offset.y)-.73,offset.x+offset.y-3.9));
    }
    return d;
}
inline float clockInk(float2 p,Frame f) {
    if(f.stats.w<0 || abs(p.x)>32 || abs(p.y)>11) return 0.;
    int t=int(f.stats.w),h=t/60,m=t%60;
    int digit=p.x<0?(p.x< -15?h/10:h%10):(p.x>15?m%10:m/10);
    float2 cp=float2(abs(p.x),abs(p.y)-4.);
    if(cp.x<3) return coverage(length(cp)-1.,.52);
    p.x-=sign(p.x)*(abs(p.x)<15?9:21);
    return coverage(digitField(p,digit),.52);
}
} // namespace face

#define SCENE_INPUT face::Vertex vin [[stage_in]], constant face::Frame &f [[buffer(0)]], \
    constant face::Quad *objects [[buffer(1)]], face::Tex surfaceMap [[texture(0)]], \
    face::Tex atlas [[texture(1)]]
#define SCENE_SETUP float2 P=vin.point; Quad a=objects[vin.index]; float2 p=P-a.rect.xy; \
    [[maybe_unused]] float t=f.stats.x; if(a.tag.x==4) return overflowTag(p,atlas);
