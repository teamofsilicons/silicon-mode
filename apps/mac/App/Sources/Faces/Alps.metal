#include "Field.h"
using namespace field;
using namespace face;

namespace ranges {
constant float3 midnight=float3(.028,.024,.099);
float3 pine(float3 c,float2 p,float h,float seed,float3 color) {
    float y=1.+p.y/h;
    if(y<0 || y>1 || abs(p.x)>.365*h)return c;
    float l=p.x/h;
    if(abs(l)<.014*y+.004)return color;
    float level=fract(9.*y+seed*.71+.23*sin(y*31.+seed));
    float sweep=.035+.225*y;
    float width=sweep*(.48+.51*level);
    float needles=.32*noise(float2(p.x*.16,seed+floor(y*9.)))+.15*noise(p*.39);
    width*=.74+needles;
    float down=y-.14*abs(p.x/h)+.035*needles;
    if(abs(l)<width && down<.892+.072*noise(float2(p.x*.15,seed))) {
        float edge=smoothstep(.45,1.,abs(l)/width)*step(.63,level+.29*needles);
        c=color*(.87+.16*level+.16*needles);
        c+=float3(.086,.098,.165)*edge*step(.51,needles*1.6);
    }
    return c;
}
float3 lakeside(float2 p) {
    float a=hash(p);
    float y=p.y;
    float2 uv=p/float2(800,500);
    float3 sky=mix(float3(.018,.02,.109),float3(.154,.138,.426),smoothstep(-508.,-237.,y));
    sky=mix(sky,float3(.67,.322,.574),smoothstep(-328.,-100.,y));
    sky+=float3(.87,.364,.145)*glow((p-float2(137,-121))*float2(.32,1.),151.);
    float2 v=rot(p,.53);
    float milky=cloud(v*.012)*fall(119.,v.y+201.);
    sky+=float3(.148,.21,.32)*milky*(.86+.65*noise(p*.114));
    sky+=float3(.97,.84,.91)*step(.996-.01*milky,a)*(.32+.65*hash(p+97.));
    float2 moon=p-float2(-322,-345);
    float r=length(moon);
    sky+=float3(.38,.318,.43)*(.56*glow(moon,83.)+.39*glow(moon,39.));
    if(r<44. && length(moon-float2(14,-14))>41.)
        sky=mix(float3(1.,.83,.631),float3(1.,.99,.865),noise(moon*.097));
    // Wispy illuminated cloud banks above the ridges.
    float2 d=p*float2(.0031,.027);
    float cloudbank=cloud(d+2.*noise(p*.004))-.0008*abs(y+210.);
    if(cloudbank>.536)sky=mix(sky,float3(.37,.183,.401),.76);
    if(cloudbank>.63)sky+=float3(.24,.069,.062);
    if(y< -320.)return sky;
    for(int i=0;i<3;i++){
        float k=float(i);
        float m=p.x*(.0049+.002*k)+k*49.71;
        float ridge=abs(fract(m*.41+.65)*2.-1.);
        float ht=abs(.16*cos(m*4.1))+.73*ridge+.28*noise(float2(m*7.3,k));
        float silhouette=-287.+ht*118.+k*71.+noise(float2(m*26.,42.))*14.-sq(uv.x)*41.;
        float z=y-silhouette;
        if(z<0.)continue;
        float2 rock=float2(p.x-.63*z,y)*float2(.042,.016);
        float slope=noise(rock)+.42*noise(rock*3.4)+.25*a;
        float ledge=noise(rock*.34)*51.+16.*a+19.*sin(rock.x*.66);
        float3 shadow=mix(float3(.227,.168,.392),float3(.059,.074,.196),k*.48);
        float3 peak=mix(float3(.96,.574,.574),float3(.346,.294,.501),k*.47);
        float light=step(.86,slope);
        sky=mix(shadow,peak,(.16+.4*light)*(1.-smoothstep(0.,116.,z)));
        if(z<ledge-13.-k*19. && slope>.62) sky=mix(peak,float3(1,.823,.708),light*.59);
        sky=mix(sky,float3(.285,.219,.47),.35*smoothstep(0.,81.,z));
    }
    for(int l=0;l<3;l++){
        float x=p.x/(8.+5.*l), b=floor(x),seed=b+83.*l;
        float height=13.+(17.+13.*l)*noise(float2(x*.53,seed));
        float base=-37.+l*21.-.0001*sq(p.x)+9.*sin(x*.138+l);
        float3 pineColor=mix(float3(.105,.139,.276),float3(.042,.061,.163),float(l)/2.);
        if(y>=base)sky=pineColor;
        sky=pine(sky,float2((fract(x)-.5)*(8.+5.*l),y-base),height,seed,pineColor);
    }
    return sky;
}
float3 tent(float2 q,float3 c) {
    float2 p=q-float2(-527,90);
    if(abs(p.x)>204.||abs(p.y)>157.)return c;
    float3 gold=float3(1.,.64,.21);
    c+=gold*.31*glow(p,105.);
    c+=gold*.34*glow((p-float2(7,23))*float2(.65,2.),76.);
    float roof=p.y+109.-1.04*abs(p.x+34.);
    float peak=p.y+109.-.22*(p.x+34.);
    float flap=p.x+34.;
    if(p.y<9.-.043*p.x && peak>0 && p.x> -147. && p.x<154. && p.y>p.x*1.07-155.) {
        if(roof>0.) {
            c=mix(float3(1.,.48,.078),float3(1,.926,.498),saturate(1.-abs(flap)/106.));
            if(abs(flap)<(p.y+106.)*.34)c=float3(.45,.171,.146)+.41*gold*glow(p+float2(44,16),48.);
            if(abs(roof)<6.||abs(flap)<2.)c=midnight;
        } else if(p.x> -34.) {
            c=mix(float3(.438,.169,.191),float3(.962,.481,.118),saturate(.9-p.x/211.));
            c*=.81+.19*step(.37,fract((p.y-p.x)*.036));
        }
    }
    if(segment(p,{-33,-108},{-167,25})<1.35||segment(p,{-35,-108},{94,15})<1.5)c=float3(.161,.075,.146);
    return c;
}
}
kernel void buildSMEmbers(uint2 id [[thread_position_in_grid]],Surface output [[texture(0)]]) {
    float2 p=(st(id,output)-.5)*float2(2000,1000);
    float3 c;
    float bank=87.-.00016*sq(p.x)+9.*sin(p.x*.012)+9.*noise(p*.027);
    if(p.y<0.)c=ranges::lakeside(p);
    else if(p.y<bank) {
        float2 reflected=float2(p.x+21.*(noise(p*float2(.03,.47))-.5),-p.y*3.);
        c=mix(ranges::lakeside(reflected),float3(.08,.093,.261),.54);
        float shimmer=step(.64,noise(p*float2(.017,.78)));
        c+=float3(.99,.54,.369)*glow((p-float2(107,56))*float2(.3,1.2),61.)*shimmer*.69;
    } else {
        float rough=cloud(p*float2(.018,.064));
        c=mix(float3(.035,.022,.079),float3(.168,.128,.229),floor(rough*7.)*.143);
        c+=float3(.22,.053,.049)*glow((p-float2(0,267))*float2(.51,1.),182.);
        if(rough>.73)c+=float3(.087,.044,.064);
    }
    for(int k=0;k<2;k++){
        float side=k>0?1.:-1.;
        if(p.x*side<333.)continue;
        for(int i=0;i<9;i++){
            float seed=hash(float2(k,i));
            float x=435.+50.*float(i)+seed*17.;
            float h=(63.+seed*185.)*(i<4?.87:1.72);
            float y=44.-i*5.+seed*59.;
            c=ranges::pine(c,p-float2(side*x,y),h,seed,float3(.037,.054,.123)*(1.+.39*seed));
        }
    }
    c=ranges::tent(p,c);
    c=ranges::pine(c,p+float2(777,-259),886.,.4,float3(.017,.023,.071));
    c=ranges::pine(c,p-float2(734,168),624.,.82,float3(.026,.024,.071));
    float path=smoothstep(453.,849.,abs(p.x)+p.y*.23);
    if(p.y>68. && path>.1) {
        float leaf=noise(p*float2(.092,.063))+.21*hash(p);
        if(leaf+path*.41>.845)c=float3(.079,.066,.154)+.058*step(.64,leaf);
        if(leaf+path*.51>1.15)c=float3(.036,.033,.099);
        if(hash(p)>.975)c+=float3(.28,.142,.24)*path;
    }
    c*=1.-.32*smoothstep(260.,508.,p.y);
    put(output,id,floor(c*57.+.5)/57.);
}
