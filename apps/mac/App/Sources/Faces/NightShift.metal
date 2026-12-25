#include "SceneTypes.h"
using namespace face;

namespace tenement {
float rain(float2 P,float t,float s) {
    float2 v=(P+float2(t*47.,-t*478.))/s;
    v.x+=v.y*.098;
    float2 rnd=hash2(floor(v/float2(54,192)));
    float2 p=(fract(v/float2(54,192))-.14-rnd*.72)*float2(54,192);
    return fall(.67,p.x)*fall(4.+hash(rnd)*11.,p.y)*rnd.y;
}
float3 skyline(float2 P,Frame f,Tex city) {
    float t=f.stats.x;
    float2 uv=coverUV(P,f);
    float3 color=city.sample(sampleLinear,uv).rgb;
    // Occasional lit windows, distant aircraft strobes and an aerial above the roof.
    float2 cell=floor(P/float2(15.,14.));
    float r=hash(cell);
    float fade=sin(r*28.+t*.65);
    if(uv.y>.489&&r>.92) {
        float2 sub=fract(P/float2(15.,14.))-.5;
        color+=float3(1.,.53,.21)*.35*glow(sub*float2(1.,1.6),.24)*smoothstep(.49,.89,fade);
    }
    float2 aircraft=P-float2(fract(.021*t+.66)*f.display.x*1.2-f.display.x*.6,-245.+29.*sin(.141*t));
    color+=float3(1.,.59,.32)*glow(aircraft,2.3)*(.35+.65*step(.75,sin(t*4.)));
    color*=float3(.82,.83,.984);
    color+=float3(.38,.59,1.)*.08*glow(P-float2(0,-96),388.);
    return color;
}
float3 interior(float2 p,float2 crt,Quad a) {
    float seed=a.tag.w;
    float2 q=p;
    float3 gold=float3(1,.664,.264);
    float3 wood=float3(.233,.112,.132);
    float3 shade=float3(.084,.042,.109);
    float3 milk=float3(.92,.749,.546);
    float3 lamp=gold*float3(1.,.84,.76);
    float4 c=solid(mix(float3(.24,.153,.188),float3(.086,.058,.129),smoothstep(0.,136.,abs(q.y))));
    c.rgb+=.033*step(.94,fract((q.x+163.)*.026));
    // Plywood shelves with differently sized jackets, bindings and spines.
    float2 shelf=q-float2(67,-83.-11.*sin(seed*6.8));
    if(abs(shelf.x)<87.) {
        box(c,shelf,float2(86,4),1.,wood);
        c.rgb*=1.-.54*glow(shelf*float2(.061,1),10.);
        float col=floor((shelf.x+90)/11.);
        float k=hash(float2(col,seed));
        float h=21.+k*26.;
        if(shelf.y< -3.&&shelf.y> -h && k<.85) {
            c.rgb=mix(float3(.118,.166,.29),float3(.872,.422,.21),k);
            if(abs(shelf.y+10.)<1.57 || abs(shelf.y+h-5.)<1.2)c.rgb+=.23;
            if(fract((shelf.x+90)/11.)<.21)c.rgb*=.41;
        }
    }
    float2 printPos=q-float2(-52.,-91.+6.*sin(seed));
    box(c,printPos,float2(52,51),1.,wood);
    box(c,printPos,float2(47,47),1.,milk);
    box(c,printPos,float2(41,40),0.,mix(float3(.127,.125,.236),a.tint.rgb,.3));
    if(seed==2. || seed==5.) {
        // A geometric screen print and a crescent over the distant skyline.
        if(seed==2.){
            for(int j=0;j<3;j++){
                float2 tile=rot(printPos+float2(13.-j*13.,1.),-.46);
                box(c,tile,float2(6.,28.),1.,mix(a.tint.rgb,milk,.37*j));
            }
        } else {
            disc(c,printPos,26.,milk);
            disc(c,printPos-float2(9.,-7.),21.,shade);
        }
    } else if(fmod(seed,2.)==1.){
        disc(c,printPos,31.,shade);
        disc(c,printPos,10.,a.tint.rgb);
        disc(c,printPos,3.,milk);
    } else {
        disc(c,printPos+float2(6,9),19.,float3(1.,.525,.165));
        float y=printPos.y;
        if(abs(printPos.x)<41.&&y<40.&&y>10.+11.*sin(.076*printPos.x+seed))c.rgb=shade;
    }
    // Cork board and pinned notes.
    for(int j=0;j<3;j++) {
        float2 memo=rot(q-float2(21.+29.*j,-67.+4.*sin(seed+j)),.11*sin(j*8.+seed));
        box(c,memo,float2(12,14),1.,mix(milk,a.tint.rgb,.18*j));
        if(memo.y<5. && memo.y> -4. && abs(memo.x)<8.&&fract(memo.y*.24)<.4)c.rgb*=.67;
        disc(c,memo+float2(0,11),1.9,shade);
    }
    float2 cord=q-float2(-117.+7.*sin(seed),-71.+11.*cos(seed));
    if(cord.y<0&&abs(cord.x)<1.3)c.rgb=shade;
    disc(c,cord,8.,float3(1,.962,.702));
    if(cord.y<0.)disc(c,cord,23.,mix(lamp,wood,.35));
    c.rgb+=lamp*(.83*glow(cord,19.)+.58*glow(cord*float2(.86,.61),74.));
    c.rgb+=lamp*.21*glow(cord-float2(0,98),72.);
    // A metal monitor and its stand, a veneered desk with sliding storage.
    if(q.y>72.) {
        c.rgb=mix(wood,shade,smoothstep(62.,160.,q.y));
        if(q.y<87.)c.rgb+=float3(.405,.211,.129);
        float2 drawer=q-float2(0,119);
        drawer.x=fract((drawer.x+35.)/107.)*107.-53.5;
        box(c,drawer,float2(51.,25.),1.,wood);
        box(c,drawer,float2(13,1.8),1.,milk*.68);
    }
    // The monitor, lamp and props share one reflected light pool on the worktop.
    float3 alloy=mix(float3(.89,.758,.61),float3(.23,.225,.31),step(.5,fmod(seed,2.)));
    float3 light=signal(a);
    c.rgb*=1.-.62*glow((crt-float2(5,3))*float2(.57,1),70.);
    box(c,crt-float2(0,59),float2(13,18),2.,alloy*.61);
    box(c,crt-float2(0,72),float2(42,3),1.,alloy);
    box(c,crt,float2(103,59),9.,shade);
    box(c,crt,float2(101,57),8.,alloy*(.89-.22*crt.y/57.));
    box(c,crt+float2(0,3),float2(96,49),6.,float3(.029,.018,.055));
    box(c,crt-float2(0,51),float2(8.,.94),.6,shade,.64);
    disc(c,crt-float2(90,51),1.87,light);
    c.rgb+=light*glow((q-float2(0,82))*float2(.098,1.),14.)*.24*a.motion.w;
    // Keyboard, stacked journals, a cup and the small plant on the far side.
    float2 keys=q-float2(0,77);
    box(c,keys,float2(66,6),2.,shade);
    box(c,keys+float2(0,1),float2(64,4),1.,milk*.82);
    if(abs(keys.x)<62. && abs(keys.y+2.)<3.2 && fract(keys.x*.142)<.216)c.rgb*=.48;
    float2 book=q-float2(-127,68);
    for(int i=0;i<2;i++){
        float2 b=book+float2(-3*i,8*i);
        box(c,b,float2(25,4),1.,i==0?a.tint.rgb:shade);
        box(c,b+float2(2,0),float2(22,2),1.,milk*.87);
    }
    float2 cup=book+float2(0,26);
    ink(c,milk,coverage(abs(length(cup+float2(13.,0.))-7.)-1.9));
    box(c,cup,float2(12,14),3.,milk);
    box(c,cup+float2(0,13),float2(11,1.2),1.,wood);
    box(c,cup-float2(8,0),float2(2,9),1.,float3(1,.987,.826));
    float2 pot=q-float2(134,61);
    for(int j=0;j<5;j++) {
        float2 l=rot(pot+float2(0,14),float(j-2)*.54+seed*.1);
        ink(c,float3(.123,.31,.19)+float(j)*.028,coverage(length((l+float2(0,14))*float2(3.,1.))-18.));
    }
    box(c,pot,float2(14,13),3.,float3(.646,.248,.153));
    box(c,pot+float2(0,10.),float2(17,3),1.,float3(.94,.474,.197));
    return c.rgb;
}

// Tiny screens face the street. Their light and cursor respond to the actual
// session, with no question content or log text on the glass.
float4 workstation(float2 p,Quad a,Tex atlas) {
    float sd=rect(p,float2(93,46),4.);
    if(sd>1.) return 0.;
    float3 hue=signal(a);
    float v=a.tag.w;
    float beat=a.motion.x*(.74+.31*hash(float2(v,29)))+v*2.1;
    float flash=exp(-3.2*a.motion.y);
    float level=.38+.62*a.motion.w;
    float3 panel=float3(.032,.037,.094)+hue*(.07+.12*glow(p+float2(54,15),68.));
    float4 c=solid(panel);
    box(c,p+float2(0,39),float2(93,7),0.,mix(panel,hue,.23));
    for(int j=0;j<3;j++)disc(c,p+float2(84.-7.*j,39.),1.84,mix(hue,float3(1.),.2*j));
    box(c,p+float2(0,39),float2(12,.95),.5,float3(.86,.88,1.),.57);
    float2 icon=p+float2(53.,-6.);
    c.rgb+=hue*(.2+.34*flash)*glow(icon,34.);
    over(c,mark(atlas,a,icon,53.));
    float2 q=p-float2(33.,6.);
    if(a.tint.w>0.) {
        childPanes(c,q,float2(54,35),a,atlas);
    } else if(a.tag.z>0.) {
        ink(c,hue,stamp(q*.45,a));
        c.rgb+=hue*.32*glow(q,21.);
    } else if(abs(q.x)<47.&&abs(q.y)<29.) {
        float mode=v;
        // Each desktop has a different program in the foreground.
        if(mode==0.) {
            float row=floor((q.y+28.)/8.);
            float y=q.y+24.-row*8.;
            float x=q.x+46.-6.*fmod(row,3.);
            float width=25.+36.*hash(float2(row,v));
            if(row==6.)width=8.+floor(fract(beat*.31)*10.)*4.;
            float3 color=mix(hue,float3(.85,.904,1.),row==2.||row==4.?.89:.26);
            if(x>=0.&&x<=width)ink(c,color,coverage(abs(y)-1.55)*(.76+.24*step(.18,fract(x*.076))));
            if(row==6.&&sin(beat*4.)>0.)box(c,float2(x-width-4.,y),float2(1.3,3.3),0.,color);
        } else if(mode==1.) {
            float i=floor((q.x+47.)/6.);
            float h=3.+(15.+6.*flash)*abs(sin(beat*1.65+i*.28))*abs(cos(i*1.6+beat*2.6));
            box(c,float2(fract((q.x+47.)/6.)*6.-3.,q.y),float2(1.65,h),1.,hue);
            c.rgb+=hue*.21*fall(24.,q.y);
        } else if(mode==2.) {
            float2 cell=floor((q+float2(46,27))/float2(23.,18.));
            float2 r=fract((q+float2(46,27))/float2(23.,18.))-.5;
            float id=cell.x+4.*cell.y;
            float on=step(id,fmod(floor(beat*1.65),12.));
            box(c,r*float2(23,18),float2(9,7),2.,mix(panel,hue,.21+.64*on));
            if(on>0.)disc(c,r*float2(23,18),2.,float3(1,.946,.73));
        } else if(mode==3.) {
            // Turntable view of a wireframe model.
            float2 u=float2(cos(beat),sin(beat)*.38)*20.;
            float2 w=float2(sin(beat),-cos(beat)*.38)*20.;
            for(int i=-1;i<=1;i+=2){
                float2 z=float2(0,14*i);
                for(int j=-1;j<=1;j+=2) {
                    ink(c,hue,coverage(segment(q-z-u*j,w,-w)-1.));
                    ink(c,hue,coverage(segment(q-z-w*j,u,-u)-1.));
                    ink(c,hue,coverage(segment(q-w*j-u*i,z,-z)-1.));
                }
            }
        } else if(mode==4.) {
            float x=q.x*.11+beat;
            float curve=sin(x)*12.+sin(x*2.8)*6.;
            float next=cos(.64*x)*14.;
            ink(c,hue,.22*smoothstep(curve-1.,curve+1.,q.y));
            ink(c,hue,coverage(abs(q.y-curve)-1.6));
            ink(c,float3(.91,.94,1.),coverage(abs(q.y-next)-.88));
        } else {
            float row=floor((q.y+27.)/11.);
            float2 pos=float2(q.x+34.,q.y+22.-row*11.);
            float fill=fract(beat*.215+hash(float2(row,6.)));
            disc(c,pos,2.5,hue);
            box(c,pos-float2(39,0),float2(32,1.9),1.,hue,.21);
            box(c,pos-float2(7.+32.*fill,0),float2(32.*fill,1.9),1.,hue);
        }
    }
    c.rgb*=.965+.035*cos(p.y*2.14);
    c.rgb+=hue*(.084+.12*flash)*glow(p,79.);
    c.rgb*=.76+.24*level;
    return c*coverage(sd);
}

float4 office(float2 p,Quad a,Frame f,Tex atlas) {
    float3 tint=a.tint.rgb;
    float s=f.style.x;
    float2 q=p/s;
    float2 b=float2(.438,.441);
    float pane=rect(q,b,.004);
    float4 result=0.;
    box(result,q*s,float2(.459,.476)*s,3.,float3(.068,.047,.09));
    if(pane<=.003){
        bool mirror=fmod(a.tag.w,2.)==1.;
        // Reverse the architecture, but never reverse the logo.
        float2 v=q*(mirror?float2(-1.,1.):float2(1.));
        float zoom=1.+.015*fmod(a.tag.w,3.);
        float2 uv=.5+v/(b*2.*zoom)+float2(0.,.048*(zoom-1.)/.16);
        float2 pos=(uv-.5)*330.;
        float2 crt=pos;
        float3 bg=interior(pos,crt,a);
        float open=1.-(a.tag.z==2.?smoothstep(.12,1.42,a.motion.z):0.);
        float active=a.motion.w;
        float glowLevel=.47+.42*active+.06*sin(a.motion.x*8.)+.19*exp(-2.*a.motion.y);
        float3 cast=mix(tint,float3(1.,.65,.266),.25);
        bg=mix(bg,bg*cast*1.36,.44)+cast*.12*glow(pos,190.);
        bg*=.81+.19*active;
        float light=glow(pos-float2(-97,-86),84.);
        bg+=float3(1.,.51,.17)*light*(.06+.32*(1.-active));
        bg+=tint*glow(crt*float2(.67,1.),89.)*glowLevel*.39;
        float4 c=solid(bg);
        float2 screen=crt*(mirror?float2(-1.,1.):float2(1.))+float2(0,3);
        over(c,workstation(screen,a,atlas));
        // Interior shutter and exterior rain-lit glass.
        float yOpen=mix(.91,.06+.048*fract(a.tag.y*.64),open);
        float blind=uv.y-yOpen;
        if(blind<0.) {
            float3 shade=float3(.064,.068,.137)+.013*floor(4.*fract(uv.y*32.));
            c.rgb=mix(c.rgb,shade,.935);
        }
        c.rgb+=float3(.33,.29,.59)*(.052+.092*step(.84,fract(q.x*.85+q.y*.5)));
        c.rgb*=.79+.21*glow(pos,158.);
        c.rgb+=float3(.98,.65,.48)*.16*coverage(abs(q.y+.343)*s-1.);
        c.rgb*=1.-.71*coverage(abs(q.y+.357)*s-3.);
        over(result,c*coverage(pane*s));
    }
    box(result,p-float2(0,.469*s),float2(.479*s,.021*s),1.,float3(.183,.14,.219));
    box(result,p-float2(0,.451*s),float2(.48*s,1.),.75,float3(.63,.39,.39));
    float2 plate=p-float2(0,.552*s);
    float width=f.flags.x>0.?min(.458*s,143.):17.;
    box(result,plate,float2(width,18.),4.,float3(.06,.061,.124));
    float x=f.flags.x>0?-width+14.:0.;
    float2 indicator=plate-float2(x,0.);
    ink(result,signal(a),stamp(indicator,a));
    if(f.flags.x>0.)over(result,title(atlas,a,plate-float2(9,0),min(256.,width*2.-29.),1));
    return result;
}
}
fragment float4 SMNightShift(SCENE_INPUT) {
    SCENE_SETUP
    if(a.tag.x==1.) {
        float4 c=tenement::office(p,a,f,atlas);
        c.rgb+=c.a*grain(vin.position.xy)*.025;
        if(f.flags.y>.5)c.rgb+=c.a*.16*tenement::rain(P,t,1.);
        return c;
    }
    float3 color=tenement::skyline(P,f,surfaceMap);
    float width=f.style.x, total=max(3.,f.stats.y)*width*.5+43.;
    float top=109.-width*.59;
    float2 q=float2(P.x,P.y-top);
    float3 iron=float3(.067,.062,.132);
    float3 beam=float3(.135,.105,.195);
    float4 c=solid(color);
    for(int side=-1;side<=1;side+=2) {
        float2 r=q-float2(side*(total-53.),0.);
        box(c,r+float2(0,54),float2(2.,54),.5,iron);
        for(int j=0;j<3;j++) box(c,r+float2(0,64+14*j),float2(23-j*4,1.1),0.,iron);
        float2 light=r+float2(0,110);
        float strobe=.42+.58*smoothstep(.64,.81,sin(t*3.37+side*.34));
        c.rgb+=float3(1.,.24,.075)*strobe*(glow(light,4.)+.33*glow(light,21.));
        float x=(P.x*side-total+53.)/435.;
        if(x>0.) {
            float y=q.y+69.-144.*x*(1.-x)+x*114.;
            ink(c,iron,coverage(abs(y)-1.3));
            ink(c,iron,coverage(abs(y-10.-16.*x)-1.1));
        }
    }
    // Rooftop air conditioning plant, concrete coping, vent louvers and a small amber clock.
    float2 unit=q+float2(total*.52,21.);
    box(c,unit,float2(91.,24.),2.,beam);
    box(c,unit+float2(0,24.),float2(95.,2.),.5,float3(.47,.28,.31));
    if(abs(unit.x)<79.&&abs(unit.y)<17.) ink(c,iron,.81*step(.32,fract(unit.x*.24)));
    float2 clock=q-float2(total*.56,-24.);
    if(f.stats.w>=0.) {
        box(c,clock,float2(73.,25.),5.,iron);
        box(c,clock,float2(63.,19.),2.,float3(.088,.057,.096));
        c.rgb+=float3(1.,.55,.17)*(clockInk(clock/1.39,f)+.083*glow(clock,46.));
    }
    if(abs(q.x)<total&&q.y>=0.) {
        float3 concrete=mix(beam,iron,smoothstep(0.,width*1.5,q.y));
        float2 brick=q*float2(1./55.,1./19.);
        brick.x+=floor(brick.y)*.5;
        concrete+=.038*grain(floor(brick))-.018*step(.935,fract(brick.y));
        c.rgb=concrete*.89;
        if(f.stats.y<3.) {
            float u=abs(q.x)-width;
            if(abs(u)<.405*width && abs(P.y-109.)<.43*width && abs(q.x)>width*f.stats.y*.5) {
                c.rgb=iron*.8+.04*fract(P.y*.099);
            }
        }
    }
    box(c,q-float2(0,9),float2(total+15.,13.),1.,iron);
    box(c,q,float2(total+17.,4.),1.,float3(.252,.17,.248));
    box(c,q+float2(0,4),float2(total+17.,1.),1.,float3(.87,.49,.41));
    // Commuter line crosses the viaduct below the roof. Muted pools of light roll
    // down the road when each car passes.
    float2 rail=P-float2(0,381);
    if(rail.y> -47.){
        float u=rail.x+f.display.x*.5+3750.-fmod(245.*t+2190.,f.display.x+3710.);
        if(rail.y<16. && u>0 && u<2034.) {
            float2 car=float2(fmod(u,339.)-169.5,rail.y+13.);
            box(c,car,float2(168.,30.),6.,float3(.294,.279,.389));
            box(c,car-float2(0,21.),float2(168,5),0.,float3(.84,.21,.127));
            if(abs(car.x)<151.){
                float2 w=float2(fract(car.x/39.)*39.-19.5,car.y+4.);
                float rnd=hash(float2(floor(u/39.),2.));
                box(c,w,float2(15.,12.),2.,float3(1.,.797,.428)*(.39+.57*rnd));
                if(w.y> -3 && w.y<9 && abs(w.x)<7.*rnd)c.rgb*=.46;
            }
        }
        if(rail.y>=15.)c.rgb=float3(.051,.041,.105)+.069*step(rail.y,19.);
        if(rail.y>41.)c.rgb+=.043*step(.87,fract((rail.x+rail.y)*.014));
    }
    if(f.flags.y>.5) c.rgb+=.24*tenement::rain(P,t,1.)+.119*tenement::rain(P+56.,t,.65);
    c.rgb*=1.-.47*smoothstep(.32,.58,P.y/f.display.y);
    return c+solid(grain(vin.position.xy)*float3(.021))*float4(1.,1.,1.,0.);
}
