#include "Field.h"
using namespace face;

namespace pond {
// Lateral undulation increases toward the caudal peduncle. The head is nearly rigid.
float spine(float x,float phase,float bend) {
    float u=saturate((125.-x)/367.);
    float tail=smoothstep(.63,1.,u);
    return (sin(6.7*u-phase)*39.*u*u+sin(4.4*u-phase*.56)*9.*u)
        + bend*u*u*84.+tail*13.*sin(5.32-phase);
}
float girth(float x) {
    float u=saturate((144.-x)/295.);
    float head=46.*sqrt(saturate(1.-sq(max(0.,.976-u*2.95))));
    float tail=1.-smoothstep(.34,1.,u)*.781;
    return head*tail;
}
float fleck(float2 p,float seed) {
    float2 q=p*.029+float2(2.63,34.8)*seed;
    return .68*noise(q)+.23*noise(q*2.81)+.09*noise(q*9.73);
}
float4 swimmer(float2 q,Quad a,float t) {
    float v=a.tag.w,phase=a.motion.x*4.1+v*1.6;
    float x=q.x,y=q.y-spine(q.x,phase,a.detail.w),b=abs(y);
    float w=girth(x);
    float4 c=0.;
    float3 ivory=float3(1,.965,.876), vermilion=float3(1.,.225,.055),inkBlue=float3(.062,.104,.167);
    float3 gold=float3(1.,.69,.11);
    float3 accent=v==2?gold:v==4?float3(.31,.38,.52):v==5?float3(1.,.37,.28):vermilion;
    float3 base=v==2?gold:v==4?inkBlue:ivory;

    // Translucent paired fins, with individual fan rays.
    for(int k=0;k<2;k++) {
        float2 s=float2(x-(k==0?68.:-53.),b-(k==0?26.:15.));
        s=rot(s,-.19*cos(phase*.81+sign(y)*.43));
        float2 uv=rot(s, .81);
        float radius=length(uv);
        float theta=atan2(uv.y,-uv.x);
        float len=(k==0?77.:48.)*(1.+.029*sin(theta*54.));
        float span=.44+.16*sin(radius*.035);
        float shape=smoothstep(.0,.69,1.-sq(theta/span));
        float edge=radius-len*sqrt(shape);
        if(abs(theta)<span) {
            float ray=smoothstep(.5,.98,sin(theta*54.+radius*.018));
            ink(c,mix(float3(.75,.74,.59),ivory,.6+.36*ray),coverage(edge)*(.87-.36*radius/len));
            ink(c,ivory,.63*coverage(abs(edge)-1.));
        }
    }

    // Soft forked tail, held at the tangent of the last vertebra.
    float u=(-x-123.)/112.;
    if(u>0. && u<1.2) {
        float scallop=.034*sin(66.*atan2(y,-x-98.));
        float outer=10.+47.*pow(u,1.27)+3.*sin(u*pi*2.);
        float end=.628+.455*smoothstep(.0,56.,b)+scallop*.65;
        float lobe=b-outer, tip=(u-end)*93.;
        float edge=max(lobe,tip)+sq(max(0.,1.-abs(lobe-tip)/14.))*3.5;
        float ray=pow(saturate(cos(69.*atan2(y,-x-107.)+2.*u)),3.);
        float3 tint=mix(float3(.96,.78,.52),ivory,ray*.58+.36);
        if(v==4) tint=mix(inkBlue,ivory,.19+.27*ray);
        ink(c,tint,coverage(edge)*(.92-.27*u));
        ink(c,ivory,coverage(abs(edge)-.94)*.74);
    }

    float sd=max(max(x-144.+.023*b*b,-x-151.),b-w);
    if(sd<2.) {
        float2 z=float2(x,y);
        float red=fleck(z,v+1.);
        float dark=fleck(z+float2(42,14),v+12.6);
        float3 pigment=base;
        if(v==2) pigment=mix(gold,ivory*.99,smoothstep(.48,.7,red)*.68);
        else if(v==1) {
            pigment=mix(ivory,inkBlue,smoothstep(.5,.55,dark));
            pigment=mix(pigment,vermilion,coverage(length(z-float2(76,0))-22.-noise(z*.14)*4.));
        } else {
            float pattern=smoothstep(.476,.511,red);
            if(v==0) pattern=max(pattern,coverage(length((z-float2(83,6))*float2(.76,1.))-24.));
            pigment=mix(base,accent,pattern);
            if(v==3 || v==5) pigment=mix(pigment,inkBlue,smoothstep(.571,.604,dark));
        }
        float side=b/max(w,1.);
        float2 grid=float2(x*.088, asin(clamp(y/max(w,1.),-.98,.98))*4.3);
        grid.x+=.5*floor(grid.y);
        float scale=length(float2(fract(grid.x)-.5,fract(grid.y)-.34));
        float glint=fall(.057,scale-.52)*smoothstep(40.,65.,144.-x);
        float3 lit=pigment*(1.025-.106*side-.14*smoothstep(.75,.78,side));
        lit=mix(lit,float3(.028,.26,.29),.43*smoothstep(.87,1.,side));
        lit+=.169*glint+.032*grain(floor(z*.5));
        lit+=float3(.14,.15,.14)*fall(5.,y+.52*w)*smoothstep(.0,.5,noise(z*.047));
        lit+=.13*fall(4.,b-w+3.)*step(y,0.);
        // Shoulder, gill covers, reflective dorsal ridge.
        float gill=abs(length((float2(x,b)-float2(107,24))*float2(.77,1.))-37.);
        if(x>44. && x<78.) lit*=1.-.29*fall(1.25,gill);
        if(x<40.&&x> -108.) {
            float ridge=fall(5.,y+sin(x*.08)*2.);
            lit=mix(lit,ivory,ridge*.52);
            lit*=1.-.18*fall(1.4,y-4.);
            lit+=.13*ridge*step(.35,sin(x*1.7));
        }
        lit+=float3(.17,.2,.2)*glow(z-float2(118,-8),10.);
        ink(c,lit,coverage(sd));
        float2 eye=float2(x-108.,b-32.);
        disc(c,eye,6.5,ivory);
        disc(c,eye,5.3,inkBlue);
        disc(c,eye+float2(-1,1),2.5,float3(.018,.027,.06));
        disc(c,eye-float2(1.6),1.42,float3(1));
        disc(c,float2(x-129.,b-11.),1.66,inkBlue,.6);
    }
    float barb=segment(float2(x,b),float2(137.,13.),float2(126.,36.+sin(phase)*2.));
    ink(c,ivory,coverage(barb-1.1)*.91);
    return c;
}
float2 current(float2 p, Frame f) {
    float t=f.stats.x;
    float w=smoothstep(310.,531.,p.x)*(1.-smoothstep(-296.,-163.,p.y));
    float sway=sin(p.x*.007+t*.65)+.35*sin(p.y*.021-t*1.28);
    return coverUV(p+w*float2(3.2*sway,2.6*cos(p.y*.017+.93*t)),f);
}
float caustic(float2 p,float t) {
    float2 a=p*.028;
    a+=float2(sin(a.y*1.31+t*.54),cos(a.x*.87-t*.58))*.66;
    float z=sin(a.x+t*.27)+sin(a.y*1.21-t*.31)+sin((a.x+a.y)*1.42+t*.38);
    return exp2(-abs(z)*10.);
}

}

fragment float4 SMKoi(SCENE_INPUT) {
    SCENE_SETUP
    if(a.tag.x==0) {
        float2 uv=pond::current(P,f);
        float4 bed=surfaceMap.sample(sampleLinear,uv);
        float water=1.-bed.a;
        float2 wobble=float2(sin(P.y*.081+t*.85)+sin(P.y*.143+t),sin(P.x*.041-t*.83));
        float3 c=mix(bed.rgb,surfaceMap.sample(sampleLinear,uv+.0015*wobble).rgb,water*.61);
        float glitter=pond::caustic(P,t);
        c+=water*(.097*glitter+float3(.032,.074,.088)*noise(P*.005+t*.08));
        c*=.93+.07*noise(P*.009-t*.048);
        // Sun sparkles and single blossoms riding the current.
        float2 current=P-float2(t*8.,-t*3.);
        float2 cell=floor(current/117.);
        float2 rand=hash2(cell);
        float2 d=current-117.*(cell+.19+.62*rand);
        float fl=pow(saturate(sin(t*1.62+rand.x*83.)),13.)*rand.y;
        c+=float3(1.,.953,.68)*fl*(.25*glow(d,10.)+glow(d*float2(.27,1.9),3.)+glow(d*float2(1.6,.41),2.));
        if(f.flags.y>0&&rand.x>.81) {
            d+=float2(8.*sin(t*.34+rand.y*33.),11.*sin(t*.62+rand.y*2.));
            float2 petal=rot(d,t*.38+rand.x*71.);
            float sd=length(petal*float2(.72,1.34))-6.-.8*cos(petal.y);
            c=mix(c,float3(1,.74,.71)+.24*rand.y+.036*petal.x,coverage(sd));
        }
        c+=grain(vin.position.xy)*.022;
        return solid(c);
    }
    float scale=a.detail.z;
    float2 dir=a.detail.xy;
    float2 normal=float2(-dir.y,dir.x);
    float2 q=float2(dot(p,dir),dot(p,normal))/scale;
    float2 shadow=q-float2(dot(float2(-32,34),dir),dot(float2(-32,34),normal));
    shadow.y-=pond::spine(shadow.x,a.motion.x*4.1+a.tag.w*1.6,a.detail.w);
    float sd=max(max(shadow.x-144.,-shadow.x-166.),abs(shadow.y)-pond::girth(shadow.x));
    float4 c=solid(float3(.006,.044,.088),.48*coverage(sd,17.));
    for(int i=0;i<min(4,int(a.tint.w));i++) {
        float phase=a.motion.x*1.7+i*2.4;
        float2 local=q-float2(-53.-105.*(i%2)+9.*cos(phase),-118.-63.*(i/2)+8.*sin(phase));
        if(all(abs(local)<float2(62,41))) {
            Quad fry=a;
            fry.motion.x=a.motion.x*1.34+i;
            over(c,pond::swimmer(local/.23,fry,t));
        }
    }
    float4 fish=pond::swimmer(q,a,t);
    fish.rgb=mix(fish.rgb,float3(.04,.32,.34)*fish.a,.058+.074*(1.-a.motion.w));
    fish.rgb+=fish.a*pond::caustic(P,t)*.127;
    over(c,fish);
    float wake=length(q-float2(107,0));
    float ripples=abs(wake-153.*a.motion.y);
    float ring=fall(1.7,ripples)+.42*fall(1.3,ripples-10.);
    ink(c,float3(.88,1.,.96),ring*.77*saturate(1.-a.motion.y)*smoothstep(0.,.08,a.motion.y));
    for(int i=0;i<3;i++) {
        float age=fract(.37*a.motion.x+.3333*i);
        float2 b=q-float2(136.-age*188.,(i==1?-1.:1.)*(15.+68.*age));
        ink(c,float3(.93,1,.95),.58*fall(1.1,length(b)-(3.+2.*i))*(1.-age)*a.motion.w);
    }
    float2 uv=pond::current(P,f);
    float4 cover=surfaceMap.sample(sampleLinear,uv);
    c.rgb*=.82+.18*smoothstep(.17,.56,cover.g);
    // Attached near the ventral side of the shoulder. A leaf hides the lettering too.
    float2 anchor=(dir*42.+normal*102.)*scale;
    over(c,badge((p-anchor)/.89,a,f,atlas));
    return c*(1.-cover.a);
}
