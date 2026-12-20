#include "SceneTypes.h"
using namespace face;

namespace tube {
constant float3 green=float3(.29,1.,.77);

float4 companion(float2 p,Quad a,Frame f,Tex atlas) {
    float scale=62./a.detail.z;
    float2 end=(a.marker.zw-a.marker.xy)*scale;
    float2 q=(p-a.marker.xy)*scale;
    float span=max(1.,length(end));
    float2 axis=end/span;
    float along=dot(q,axis);
    float u=saturate((along-58.)/max(1.,span-80.));
    float slack=1.-smoothstep(100.,192.,span);
    float phase=f.light.x*3.4+a.tag.w*2.3;
    // Slack bows out. A stretched strand narrows and straightens.
    float bow=slack*(13.+5.*sin(phase))*sin(pi*u);
    float across=dot(q,float2(-axis.y,axis.x))-bow;
    float3 tint=a.tint.rgb;
    float4 c=0.;
    if(along>52. && along<span) {
        float pulse=fall(.12,u-fract(phase*.25));
        ink(c,tint,.34*fall(6.,across));
        ink(c,mix(tint,float3(1.),.24+.7*pulse),coverage(abs(across)-1.05-.58*slack));
        ink(c,float3(1.),pulse*fall(2.6,across));
    }
    float2 d=q-end;
    float r=length(d);
    ink(c,tint,.31*fall(6.,r-21.));
    disc(c,d,22.,float3(.012,.025,.039));
    ink(c,mix(tint,float3(1.),.38),coverage(abs(r-21.5)-1.55));
    over(c,mark(atlas,a,d,31.));
    return c;
}

float dotTime(float2 p,Frame f) {
    if(any(abs(p)>float2(320,105)))return 0.;
    float2 id=floor(p/6.);
    float2 cell=fract(p/6.)-.5;
    return clockInk((id+.5)*.58,f)*coverage(length(cell)-.355,.082);
}

float3 image(float2 p,Frame f) {
    float2 halfSize=f.display.xy*.5;
    float2 uv=p/halfSize;
    float3 c=float3(.012,.027,.039)+float3(.011,.043,.048)*glow(uv,1.);
    float2 grid=abs(fract(p/66.+.5)-.5)*66.;
    c+=green*(.041*fall(.65,min(grid.x,grid.y))+.12*glow(grid,1.55));
    float2 clock=p-float2(7.*sin(.047*f.stats.x),9.*sin(.03*f.stats.x));
    if(f.stats.w>=0) {
        c+=green*(dotTime(clock,f)*.52+clockInk(clock*.0966,f)*.086);
        c+=green*.023*glow(clock*float2(.41,1.),134.);
    }
    float2 margin=halfSize-abs(p)-f.style.z;
    float2 ticks=abs(fract(p/33.+.5)-.5)*33.;
    float notches=max(coverage(max(ticks.x-.67,abs(margin.y-10.)-3.)),
                      coverage(max(ticks.y-.67,abs(margin.x-10.)-3.)));
    c+=green*(.24*notches+.33*fall(1.5,min(margin.x,margin.y)-1.));
    if(f.stats.y==0.) {
        // Same playfield as the occupied screen, with one luminous idle glyph.
        float2 range=2.*(halfSize-f.style.z-38.);
        float2 center=(2.*abs(fract((f.light.x*float2(181.,127.)+173.)/(2.*range))-.5)-.5)*range;
        float2 q=p-center;
        float sd=min(segment(q,{-32,29},{0,-30}),segment(q,{-32,29},{32,29}));
        c+=green*(coverage(sd-6.)+.53*fall(13.,sd)+.2*glow(q,66.));
    }
    return c;
}

// Two time scales. A hot highlight falls fast, then a dimmer green-biased residue
// persists. Decay is integrated in seconds, including at variable frame intervals.
float3 afterglow(float3 old,float dt) {
    float3 decay=float3(3.13,2.4,4.75);
    float3 k=exp(-decay*dt);
    return max(0.,old*k/(1.+(1.-k)*old*float3(2.68,2.96,2.80))-.033*dt);
}

float3 glass(float2 p,float2 pixel,Frame f,Tex video) {
    float t=f.stats.x;
    float2 halfSize=f.display.xy*.5;
    float2 v=p/halfSize;
    float2 q=p*(1.+.069*v.yx*v.yx+.009*v*v);
    float2 uv=q/f.display.xy+.5;
    float edge=rect(q,halfSize-f.style.z,46.);
    // Dark moulded surround, a beveled inner lip and the reflected edge of the glass.
    float3 bezel=mix(float3(.025,.024,.031),float3(.085,.081,.088),saturate(v.y*.45+.5));
    bezel*=.81+.19*grain(floor(pixel));
    bezel*=.48+.52*smoothstep(6.,20.,edge);
    bezel+=float3(.17,.19,.214)*fall(1.68,edge-11.)*saturate(v.y+.4);
    bezel+=float3(.103,.134,.142)*fall(2.,edge-4.)*saturate(.2-v.y);
    if(edge>16.)return bezel;

    // All video, including titles, badges and the clock, passes through one electron
    // beam model. Misconvergence increases away from the optical axis.
    float2 stepUV=1./f.display.xy;
    float2 split=(float2(.53,.035)+v*(.36+.46*dot(v,v)))*stepUV;
    float3 center=video.sample(sampleLinear,uv).rgb;
    float3 red=video.sample(sampleLinear,uv+split).rgb;
    float3 blue=video.sample(sampleLinear,uv-split).rgb;
    float3 c=mix(center,float3(red.r,center.g,blue.b),.72);
    float3 spread=(red+blue)*.5;
    float2 dx=float2(stepUV.x*2.45,0),dy=float2(0,stepUV.y*1.66);
    float3 halo=(video.sample(sampleLinear,uv-dx).rgb+video.sample(sampleLinear,uv+dx).rgb+
                 video.sample(sampleLinear,uv-dy).rgb+video.sample(sampleLinear,uv+dy).rgb)*.25;
    c=.81*c+.17*spread+.23*halo;
    float lum=dot(c,float3(.299,.587,.114));
    c=mix(c,float3(lum),.234)*float3(.881,.953,.882);
    float darken=saturate(.28+.86*lum);
    // Keep the grille at device-pixel pitch. Widen bright scan lines and filter the
    // carrier in thumbnails to avoid interference patterns as the window resizes.
    if(f.flags.y>0.) {
        float pp=f.display.w/f.display.y;
        float beam=q.y/max(2.62,3.1/pp);
        float scan=.5+.5*cos(tau*beam);
        float depth=mix(.47,.28,darken)*smoothstep(.42,1.,pp);
        float3 grille=cos(pixel.x*tau/3.+float3(0,2.0944,4.1888));
        c*=(1.+depth*(scan-.63))*(1.+.137*grille);
        c+=halo*.036;
    }
    float bar=fall(.107,v.y-(fract(t*.047)*2.6-1.3));
    c*=1.+bar*.074+.018*grain(float2(floor(q.y),floor(t*24.)));
    c+=float3(.017,.025,.024)*bar;
    float2 corner=abs(v);
    c*=1.-.23*dot(v,v)*.5-.15*smoothstep(1.31,1.86,corner.x+corner.y);
    c+=.028*grain(floor(pixel*.66)+floor(t*24.));
    // Highlights are on the outside of the tube, unaffected by the aperture grille.
    float2 arc=float2(v.x+.42,v.y+.95-.065*v.x*v.x);
    float light=glow(arc*float2(.11,1.),.058)+.54*glow(arc*float2(.4,1.),.26);
    c+=float3(.21,.36,.45)*.245*light;
    c+=float3(.109,.175,.18)*fall(10.,edge+1.);
    c+=float3(.23,.416,.42)*fall(1.4,edge+2.)*saturate(.42-v.y*.5-v.x*.31);
    c*=.64+.36*smoothstep(-1.,13.,-edge);
    return mix(c,bezel,smoothstep(-1.,2.,edge));
}
}

fragment float4 SMBounce(SCENE_INPUT) {
    SCENE_SETUP
    if(a.tag.x==0) {
        float3 signal=tube::image(P,f);
        if(f.flags.z>.5) {
            float3 old=surfaceMap.read(uint2(vin.position.xy)).rgb;
            signal=max(signal,tube::afterglow(old,f.light.y));
        }
        return solid(signal);
    }
    if(a.tag.x==2.)return tube::companion(P,a,f,atlas);
    float r=a.detail.z;
    float2 d=p*(62./r);
    float3 tint=signal(a);
    float strength=.58+.42*a.motion.w;
    float rad=length(d);
    float4 c=0.;
    // The outer luminous circumference is the collision radius. A contact briefly
    // excites the phosphor at the point where the two surfaces met.
    float contact=exp(-12.*a.detail.w);
    // Shade the halo without accumulating translucent layers into a solid rectangle
    // when previous video is fed back. The luminous rim is the edge of the disc.
    float aura=(.036*glow(d,81.)+.136*fall(6.5,rad-56.))*strength*(1.-smoothstep(117.,155.,rad));
    ink(c,tint*.49,aura);
    ink(c,tint,.87*fall(1.7,rad-60.)*strength);
    ink(c,float3(.013,.021,.029),coverage(rad-53.));
    ink(c,mix(tint,float3(1),.34),coverage(abs(rad-53.)-1.95));
    float4 logo=mark(atlas,a,d,92.5);
    if(a.tag.z==2.)logo.rgb*=.55;
    over(c,logo);
    float2 indicator=d-float2(35.,-34.);
    float3 dark=float3(.019,.025,.044);
    if(a.tag.z==2.) {
        disc(c,indicator,21.,dark);
        disc(c,indicator,18.,tint);
        ink(c,dark,stamp(indicator*.54,a));
    } else {
        disc(c,indicator,12.,dark);
        ink(c,tint,coverage(abs(length(indicator)-11.)-1.1));
        ink(c,tint,stamp(indicator,a));
    }
    if(f.flags.x>.5) {
        float2 offset=d-float2(0,83.);
        ink(c,float3(.004,.008,.011),.66*glow(offset*float2(.157,1.),11.)*(1.-smoothstep(104.,153.,abs(d.x))));
        ink(c,mix(tint,float3(1),.72)*.9,title(atlas,a,offset,202.,1).a);
    }
    float2 b=P-a.detail.xy;
    ink(c,mix(tint,float3(1),.68),contact*(glow(b,16.)+.41*glow(b,47.)));
    return c;
}

fragment float4 SMTube(SCENE_INPUT) {
    return solid(tube::glass(vin.point,vin.position.xy,f,surfaceMap));
}
