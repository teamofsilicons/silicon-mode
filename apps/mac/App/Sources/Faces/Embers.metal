#include "SceneTypes.h"
using namespace face;
namespace camp {
constant float3 flame=float3(1.,.331,.065);
constant float3 sparks=float3(1.,.766,.241);
constant float3 rim=float3(.09,.062,.185);

inline float2 snap(float2 p,float stepSize) {return floor(p/stepSize+.5)*stepSize;}
inline void pixels(thread float4 &c,float2 p,float2 b,float3 color) {
    if(all(abs(p)<=b))c=solid(color);
}

float4 camper(float2 p,Quad a,Frame f,Tex atlas) {
    float t=f.stats.x;
    float activity=a.motion.w;
    float phase=t*2.4+a.tag.y*4.;
    bool asleep=a.tag.z==2;
    float2 r=p/3.4;
    float2 grid=snap(r,1.);
    float side=a.rect.x>0.?-1.:1.;
    grid.x*=side;
    float2 q=grid;
    float3 base=a.tint.rgb;
    float3 shaded=mix(base,rim,.5);
    float3 light=mix(base,float3(1.,.88,.66),.63);
    float3 warm=flame*(.29+.15*sin(t*8.+a.tag.y))*(f.stats.z>0.?1.:.16);
    float4 c=0.;
    ink(c,rim*.28,.9*glow(q*float2(.45,1.),6.));
    ink(c,base,.13*glow(q+float2(0,19.),23.));
    if(asleep) {
        // A packed, belted sleeping roll remains at a finished session's place.
        float2 roll=q+float2(0,6.);
        pixels(c,roll,{20,7},rim);
        pixels(c,roll,{19,6},shaded);
        pixels(c,roll+float2(0,3),{18,3},base);
        pixels(c,float2(abs(roll.x)-12.,roll.y),{1,6},rim);
        pixels(c,roll-float2(0,1.),{6,5},rim);
        over(c,mark(atlas,a,p+float2(0,19.),32.));

    } else {
        // Slatted log stool, two boots and a quilted body.
        pixels(c,q+float2(3.,5.),{13.,5.},float3(.17,.08,.119));
        pixels(c,q+float2(3.,10.),{13.,1.},float3(.64,.29,.15));
        float2 feet=float2(abs(q.x-2.)-7.,q.y+2.);
        pixels(c,feet,{4,3},rim*.54);
        pixels(c,feet+float2(0.,1.),{3,1.},shaded+warm*.4);
        float2 body=q+float2(0.,12.);
        pixels(c,body,{12,8},rim);
        pixels(c,body,{10,7},shaded);
        pixels(c,body+float2(-1.,2.),{10,3},base);
        // Antenna. Idle campers blink slowly. Active ones work by laptop light.
        float bob=round(.83*sin(phase)*activity);
        float2 head=q+float2(0,27.-bob);
        pixels(c,head+float2(0,12),{.5,4},light);
        pixels(c,head+float2(0,16),{2,2},rim);
        pixels(c,head+float2(0,16),{1,1},signal(a));
        ink(c,signal(a),.37*glow(head+float2(0,16),5.));
        float2 pins=float2(abs(head.x)-15.,abs(head.y)-4.);
        pixels(c,pins,{2,1},light+warm*.4);
        if(rect(head,float2(15.,11.),4.)<0.) c=solid(rim*.55);
        if(rect(head,float2(14.,10.),3.)<0.) c=solid(head.y< -8?light:head.y>6.?shaded:base);
        if(head.x==13.&&abs(head.y)<9.)c=solid(warm+light*.78);
        float2 face=head-float2(1.,0.);
        if(rect(face,float2(11.,7.),3.)<0.) c=solid(float3(.036,.034,.114)+.055*step(4.,face.y));
        float2 eye=float2(abs(face.x-1.)-5.,face.y-1.);
        if(a.tag.z==3.)eye.y+=eye.x*.54;
        bool blink=activity<.25 || sin(phase*.83)>.978;
        pixels(c,eye,blink?float2(2,0):float2(1,2),a.tag.z==3.?flame:float3(1.,.88,.61));
        pixels(c,float2(abs(face.x)-8.,face.y-4.),{1,0},float3(.86,.39,.32));
        float2 laptop=body-float2(3,3.);
        float hand=activity*round(1.5*sin(t*10.+a.tag.y));
        pixels(c,float2(abs(laptop.x)-10.,laptop.y-hand),{2,2},light);
        pixels(c,laptop,{9,7},rim);
        pixels(c,laptop,{8,6},float3(.19,.183,.31));
        pixels(c,laptop+float2(0,6),{8,0},float3(.57,.56,.71));
        pixels(c,laptop-float2(0,6),{10,0},float3(.58,.36,.25));
        ink(c,signal(a),activity*.23*glow(laptop,9.));
        over(c,mark(atlas,a,p-float2(10.8*side,-32.4),39.));
        for(int i=0;i<min(4,int(a.tint.w));i++) {
            float beat=a.motion.x*2.+i*3.7;
            float2 fly=q-float2(-24.-4.*sin(beat),-14.-9.*i+2.*cos(beat));
            ink(c,light,.62*glow(fly,4.));
            pixels(c,round(fly),{1.,1.},light);
            pixels(c,round(fly),{0.,0.},float3(1.,1.,.92));
        }
    }
    if(f.flags.x>0.) {
        float2 label=p-float2(0.,35.);
        ink(c,float3(.03,.02,.097),.73*glow(label*float2(.29,1.),20.));
        over(c,title(atlas,a,label,114.));
        ink(c,signal(a),stamp(label+float2(53.,0.),a));
    }
    return c;
}
float4 hearth(float2 p,Frame f) {
    float2 q=snap(p,3.);
    float t=f.stats.x,frame=floor(t*14.)/14.;
    float power=saturate(f.stats.z*.16667);
    float intensity=f.stats.z>0.?(.64+.35*power):.15;
    float4 c=0.;
    float2 pit=q*float2(.35,1.);
    ink(c,rim*.36,.84*glow(pit,34.));
    // River stones lit along their inside edges.
    for(int j=0;j<16;j++) {
        float th=float(j)*tau/16.;
        float2 d=q-float2(102*cos(th),28*sin(th));
        float2 a=rot(d,j*1.8);
        float l=length(a*float2(.76,1.));
        float z=dot(d,float2(cos(th),sin(th)));
        if(l<15.) {
            float3 rock=float3(.18,.113,.203)*(.66+.22*sin(j*29.));
            if(d.y< -5.)rock+=float3(.18,.103,.128);
            if(z< -3.)rock+=flame*(.65+.31*sin(j*11.+frame*8.))*intensity;
            if(l>13.)rock*=.52;
            c=solid(rock);
        }
    }
    if(length(q*float2(.32,1.))<26.) {
        float heat=hash(floor(q/5.));
        c=solid(mix(float3(.25,.046,.063),sparks,pow(heat,2.7))*(.69+.3*sin(frame*4.+heat*7.)));
    }
    for(int s=-1;s<=1;s+=2) {
        float2 logp=rot(q+float2(0,12),s*.34);
        if(all(abs(logp)<float2(68.,12.))) c=solid(mix(float3(.13,.063,.087),flame,.53*step(logp.y,-7.)*intensity));
    }
    if(f.stats.z>0.) {
        float tall=95.+power*86.+11.*sin(frame*6.3);
        float h=-(q.y+5.)/tall;
        if(h>-.055 && h<1.27) {
            float curl=sin(h*8.-frame*9.1)*13.+7.*sin(h*14.-frame*8.3);
            float x=q.x-curl*h;
            float v=noise(float2(q.x*.041,h*4.1-frame*3.6));
            float z=abs(x)/53.+h*.92 + v*.52+.12*sin(q.x*.12+frame*6.);
            if(z<1.28)c=solid(float3(1.,.219,.037));
            if(z<1.09)c=solid(float3(1.,.51,.057));
            if(z<.897)c=solid(float3(1.,.826,.197));
            if(z<.663)c=solid(float3(1.,.983,.758));
        }
    }
    float glowSize=75.+power*36.+6.*sin(frame*10.);
    c.rgb+=flame*.315*intensity*glow(q+float2(0,74),glowSize);
    // Embers rise faster near the flame and drift away in the breeze.
    if(abs(q.x)<160. && q.y<0.) {
        for(int i=0;i<29;i++) {
            float2 rnd=hash2(float2(i,57.));
            float u=fract(rnd.x+t*(.33+.37*rnd.y));
            float2 point=float2((rnd.y-.5)*109.+sin(u*6.+rnd.x*39.)*21.+u*u*59.,-19.-pow(u,.77)*243.);
            float r=length(q-point);
            ink(c,mix(flame,sparks,rnd.y),intensity*(1.-u)*(.33*fall(5.,r)+step(r,2.+rnd.y*1.5)));
        }
    }
    return c;
}
}
fragment float4 SMEmbers(SCENE_INPUT) {
    SCENE_SETUP
    float fit=f.style.x;
    if(a.tag.x==1.) return camp::camper(p/fit,a,f,atlas);
    if(a.tag.x==3.) return camp::hearth(p/fit,f);
    float2 q=P/fit;
    float3 c=surfaceMap.sample(samplePoint,stageUV(q)).rgb*shoulder(q);
    if(q.y< -244.) {
        float2 tile=floor(q/51.);
        float2 rnd=hash2(tile);
        float2 loc=q-(tile+.12+.76*rnd)*51.;
        float blink=pow(saturate(sin(t*(1.+rnd.y)+rnd.x*45.)),7.);
        c+=float3(.73,.77,1.)*blink*(glow(loc,1.75)+.58*glow(loc*float2(.31,1.8),2.));
        if(f.flags.y>0.) {
            float u=fract(t/13.+.29);
            float2 meteor=rot(q-float2(570.-u*3180.,-530.+1320.*u),.393);
            if(meteor.x>0.&&meteor.x<150.)c+=float3(1.,.75,.59)*fall(1.25,meteor.y)*sq(1.-meteor.x/150.);
        }
    }
    if(q.y> -8.&&q.y<66.&&abs(q.x)<390.) {
        float y=floor(q.y/3.);
        float highlight=sin(.054*q.x+t*1.8+23.6*y);
        c+=float3(.59,.59,.96)*.21*step(.65,highlight)*smoothstep(.24,.66,c.b);
    }
    float2 distance=q-float2(0.,251.);
    float fire=f.stats.z>0.?.66+.051*f.stats.z+.09*sin(t*7.6)+.06*sin(t*13.):.055;
    c+=float3(1.,.287,.049)*fire*(.53*glow(distance*float2(.5,1.),172.)+.28*glow(distance,129.));
    if(q.y>30.) {
        float2 cell=floor(q/119.);
        float2 rnd=hash2(cell);
        float2 insect=(cell+.5)*119.+float2(32.*sin(t*.65+rnd.x*33.),36.*sin(t*.921+rnd.y*29.));
        c+=float3(.97,.97,.42)*pow(saturate(sin(1.3*t+rnd.x*23.)),3.)*(.32*glow(q-insect,9.)+glow(q-insect,2.3));
    }
    return solid(c);
}
