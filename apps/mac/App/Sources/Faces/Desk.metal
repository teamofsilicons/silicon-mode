#include "Field.h"
using namespace face;

namespace studio {
float3 desktop(float2 z,Frame f) {
    float t=f.stats.x;
    float2 uv=z/float2(440,246);
    // A live dusk landscape on the computer's wallpaper.
    float3 color=mix(float3(.055,.102,.22),float3(.669,.379,.382),smoothstep(-.94,.13,uv.y));
    float sun=length(z-float2(226,-53));
    color+=float3(.93,.523,.232)*(.65*coverage(sun-53.)+.49*fall(172.,sun));
    float haze=field::cloud(z*float2(.007,.043)+float2(.008*t,5.));
    color+=float3(.201,.117,.144)*smoothstep(.27,.96,haze)*fall(.42,uv.y+.51);
    float2 star=floor(z/14.);
    float2 s=14.*(fract(z/14.)-.12-.76*hash2(star));
    color+=glow(s,.81)*smoothstep(.84,1.,hash(star+77.))*.46;
    for(int i=0;i<6;i++) {
        float u=uv.x*3.19+i*7.21;
        float jagged=noise(float2(u*12.4,18.))+.47*noise(float2(u*40.9,52.));
        float height=sin(u+t*.009)*.14+.07*sin(u*3.95+i)+.146*i-.12+.09*(jagged-.67);
        float3 hill=mix(float3(.465,.193,.258),float3(.018,.026,.073),float(i)*.2);
        color=mix(color,hill,smoothstep(-.004,.004,uv.y-height));
    }
    if(uv.y<-.85) {
        color*=.42;
        color+=clockInk((z-float2(383.,-228.))/.94,f)*.94;
        // Small status lights in the menu bar mirror the live session order.
        for(int j=0;j<f.stats.y;j++) color+=float3(.66,.83,1.)*.8*coverage(length(z-float2(j*14.-403.,-227.))-3.);
        color+=.53*coverage(rect(z+float2(0,227),float2(18,2),2.));
    }
    color*=1.-.19*smoothstep(.71,1.31,length(uv));
    color+=.03*glow((z+float2(318,218))*float2(.5,1.),88.);
    return color;
}
// A thin film on the glass catches the lamp and the same slatted window that
// lights the case. Evaluate in screen coordinates across the desktop and windows.
float3 glass(float3 rgb,float2 q) {
    float2 uv=q/float2(437,245);
    float d=q.x+.285*q.y;
    float pane=fall(116.,d+346.)*fall(215.,q.y+135.);
    float stripe=fract((q.y-.325*q.x)/64.);
    float blinds=smoothstep(.03,.22,stripe)*(1.-smoothstep(.66,.91,stripe));
    float3 warm=float3(1.,.737,.47);
    float3 c=rgb*(.958+.026*cos(q.y*3.14159));
    c+=warm*(.027+.074*blinds)*pane;
    c+=float3(.54,.69,1.)*.038*glow((q-float2(377,-179))*float2(.56,1.),156.);
    c+=.017*coverage(d+218.,3.)+.021*grain(floor(q*2.));
    c*=1.-.18*smoothstep(.76,1.39,length(uv));
    c*=1.-.48*exp(-max(0.,-rect(q,float2(437.,245.),17.))*.115);
    return c;
}

float4 terminal(float2 p, Quad a, Frame f, Tex atlas) {
    float2 b=a.rect.zw/f.style.x;
    float sd=rect(p,b,14.);
    if(sd>1.)return 0.;
    float t=f.stats.x;
    bool shortRow=b.y<120.;
    float3 tint=signal(a);
    float pulse=a.motion.w*(.7+.3*sin(t*2.+a.tag.y));
    float3 color=mix(float3(.039,.05,.083),float3(.087,.082,.11),.5-.5*p.y/b.y);
    color+=tint*(.041+.094*glow(p+float2(b.x,b.y),180.));
    color+=.26*tint*fall(1.,sd+1.)*(.71+.29*pulse);
    float4 c=solid(color);
    float top=-b.y;
    float y=p.y-top;
    if(y<34) {
        c.rgb+=float3(.056,.055,.057);
        float2 lights=float2(p.x+b.x-17,y-16.);
        disc(c,lights,4.2,float3(.97,.41,.35));
        disc(c,lights-float2(14,0),4.2,float3(.99,.77,.34));
        disc(c,lights-float2(28,0),4.2,float3(.32,.81,.53));
        float2 statusPoint=float2(p.x-b.x+18,y-16.);
        ink(c,tint,stamp(statusPoint,a));
        if(a.tag.z==0.) {
            for(int i=0;i<8;i++){
                float x=p.x-b.x+38.+i*4.5;
                float h=2.+5.*abs(sin(i*42.4-t*5.))*pulse;
                ink(c,tint,coverage(rect(float2(x,y-16),float2(1.32,h),1.)));
            }
        }
        ink(c,float3(.88,.92,1.),title(atlas,a,float2(p.x,y-16.),124.,2).a);
    }
    float diameter=shortRow?43.:b.x<190.?67.:77.;
    float cy=shortRow?66.:95.;
    float split=a.tint.w>0.?min(129.,b.x*.46):0.;
    float2 logo=float2(p.x+split,y-cy);
    ink(c,tint,.14*glow(logo,diameter*.78));
    over(c,mark(atlas,a,logo,diameter));
    float labelY=shortRow?103.:148.;
    float w=min(298.,(b.x-split)*1.86);
    over(c,title(atlas,a,float2(logo.x,y-labelY),min(w,shortRow?145.:183.)));
    over(c,title(atlas,a,float2(logo.x,y-labelY-(shortRow?24.:31.)),w,1)*.99);
    if(split>0.) {
        float2 q=float2(p.x,y-(shortRow?90.:122.));
        box(c,q,float2(.7,shortRow?45.:76.),.7,tint,.45);
        childPanes(c,q-float2(split,0.),float2(split*.92,shortRow?47.:74.),a,atlas);
    }
    if(f.flags.y>0. && y>(shortRow?146.:218.)) {
        float start=shortRow?149.:219.;
        float lh=shortRow?17.:26.;
        int line=int((y-start)/lh);
        if(y>=start && line<(shortRow?2:4)){
            // Retain the two newest lines in a six-agent layout.
            float count=a.detail.w;
            int j=line+int(shortRow?max(0.,count-2.):0.);
            float width=min(419.,b.x*2.-55.);
            float2 uv=float2(p.x-width*.5+b.x-34.,y-start-lh*(line+.5));
            float alpha=decal(atlas,uv,float2(width,width*64./704.),float2(1184.,a.tag.y*256.+32.+64.*j),float2(704,64)).a;
            if(j<count) {
                ink(c,tint,coverage(segment(float2(p.x+b.x-21.,uv.y),{-3,-3},{.5,0})-1.));
                ink(c,tint,coverage(segment(float2(p.x+b.x-21.,uv.y),{-3,3},{.5,0})-1.));
                ink(c,mix(tint,float3(1),.77),alpha*(j==count-1?.96:.67));
            }
        }
    } else if(f.flags.y<.5) {
        float beat=a.motion.x*3.;
        float2 q=float2(p.x,y-(shortRow?165.:267.));
        if(abs(q.x)<82.) {
            float k=floor(q.x/7.);
            float h=2.+a.motion.w*(shortRow?8.:31.)*abs(sin(k*34.+beat)*cos(k*3.1+.52*beat));
            ink(c,tint,coverage(rect(float2(fract(q.x/7.)*7.-3.5,q.y),float2(2.,h),1.)));
        }
    }
    if(a.tag.z==0.) {
        float sweep=fract(a.motion.x*.48);
        float pos=p.x-(sweep*2.-1.)*b.x;
        ink(c,tint,fall(1.4,p.y-b.y+2.)*fall(b.x*.47,pos));
    }
    float2 screen=p+a.rect.xy/f.style.x+float2(0.,121.);
    c.rgb=glass(c.rgb,screen);
    return c*coverage(sd);
}
}

fragment float4 SMDesk(SCENE_INPUT) {
    SCENE_SETUP
    float fit=f.style.x;
    float2 z=P/fit;
    if(a.tag.x==0.) {
        float3 color=surfaceMap.sample(sampleLinear,stageUV(z)).rgb*shoulder(z);
        float2 monitor=z+float2(0,121.);
        float sd=rect(monitor,float2(437.,245.),17.);
        if(sd<1.) color=mix(color,studio::glass(studio::desktop(monitor,f),monitor),coverage(sd));
        color*=1.+f.style.z*float3(.29,.196,.053)*(sd>0.?1.:.15);
        color+=float3(.26,.34,.57)*.14*glow((z-float2(0,218))*float2(.32,1.),116.);
        color+=float3(1.,.46,.09)*(.115+.012*sin(t*.72))*glow(z-float2(-637,-121),220.);
        // Rising steam over the coffee and motes backlit by the desk lamp.
        float2 steam=z-float2(-572,198);
        if(steam.y<0 && steam.y> -148. && abs(steam.x)<77.) {
            float h=-steam.y/148.;
            float x=steam.x-12.*sin(h*6.-t*1.47)-h*13.*sin(h*11.-t*.88);
            float wisp=x+17.*(noise(float2(x*.06,h*5.3-t*.46))-.5);
            float mist=fall(5.+7.*h,wisp)+.73*fall(4.+10.*h,wisp+17.*sin(h*5.+1.2*t));
            color+=float3(1.,.895,.761)*.153*mist*sin(h*pi)*(.66+.34*sin(h*18.-t*2.5));
        }
        if(sd>5.) {
            float2 cell=z+float2(0,9.*t);
            float2 rand=hash2(floor(cell/136.));
            float2 u=136.*(fract(cell/136.)-.21-.58*rand);
            u.x+=16.*sin(rand.x*27.+t*.39);
            color+=float3(1.,.76,.48)*glow(u,.84+2.3*rand.y)*.26*rand.x*fall(587.,z.x+516.);
        }
        return solid(color+grain(vin.position.xy)*.014);
    }
    return studio::terminal(p/fit,a,f,atlas);
}
