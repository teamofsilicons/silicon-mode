#include "Field.h"
using namespace field;
using namespace face;

namespace garden {
// One cell for each stone. The seed determines eccentricity, rotation and quartz striations.
float3 cobble(float2 p) {
    p+=float2(37,24)*float2(noise(p*.009),noise(p*.012+52.));
    float2 cell=floor(p/91.);
    float d=2., next=2., seed=0.; float2 local=0.;
    for(int x=-1;x<=1;x++)for(int y=-1;y<=1;y++){
        float2 h=cell+float2(x,y),u=p/91.-h-.18-hash2(h)*.64;
        float dist=length(u);
        next=min(next,max(d,dist));
        if(dist<d){d=dist;local=u;seed=hash(h-12.);}
    }
    float lit=dot(normalize(float3(local,sqrt(max(.01,.44-d*d)))),normalize(float3(-.7,-.6,.5)));
    float band=noise(p*.043)+.35*noise(p*.21)+.05*grain(p);
    float3 col=mix(float3(.045,.272,.288),float3(.431,.676,.57),seed);
    col*=.85+.29*band+.22*lit;
    col+=float3(.46,.79,.62)*fall(.035,band-.71)*.32*seed;
    return col*(.54+.46*smoothstep(.005,.38,next-d));
}
void pad(thread float4 &c,float2 p,float rad,float seed) {
    p=rot(p,seed*5.39);
    float r=length(p)/rad;
    if(r>1.09)return;
    float a=atan2(p.y,p.x);
    float s=r-1.+.014*sin(11.*a)+.006*cos(a*31.+4.*seed)+.03*sin(a*4.+seed);
    s=max(s,.162-abs(a+.08*sin(r*pi))-.067*r);
    float spoke=abs(fract(a*2.71+.21*sin(r*3.))-.5);
    float v=smoothstep(.05,.85,r);
    float dust=noise(p*.131+seed)+.24*noise(p*.45);
    float sheen=saturate(.46-.42*p.y/rad+.2*seed+.28*(dust-.5));
    float3 col=mix(float3(.061,.285,.204),float3(.758,.883,.293),sq(sheen));
    col=mix(col,float3(.918,.974,.56),(.36+.13*seed)*fall(.025,spoke));
    col+=.17*fall(.02,s+.03)+.049*fall(.062,spoke-.025)+.25*fall(.09,r);
    col*=.86+.14*v+.1*dust;
    float2 bead=p/rad+float2(.41,.15);
    col+=.42*glow(bead,.032)+.45*glow(bead+float2(.085,.049),.014);
    ink(c,float3(.02,.118,.128),.67*coverage(s-.026,.012));
    ink(c,col,coverage(s,.009));
}
void lotus(thread float4 &c,float2 p,float r) {
    if(length(p)>1.21*r)return;
    ink(c,float3(.06,.11,.13),.52*glow(p-float2(4,7),.93*r));
    for(int k=0;k<3;k++) {
        float2 u=rot(p,float(k)*.47+.15);
        float turn=atan2(u.y,u.x), a=fract(turn*1.27324+.5)-.5;
        float d=petal(u,r,r*.39,8.);
        float3 col=mix(float3(1.,.655,.676),float3(1.,.976,.812),
                       saturate(abs(a)*1.3+length(p)/r*.61-.58*k*.22));
        col-=float3(.026,.152,.165)*fall(2.4,d+1.);
        ink(c,col,coverage(d));
        r*=.79;
    }
    disc(c,p,r*.47,float3(1.,.67,.068));
    ink(c,float3(1.,.94,.44),coverage(petal(p,.68*r,.165*r,15.))*.94);
    disc(c,p,r*.25,float3(1,.891,.267));
}
void maple(thread float4 &c,float2 p,float size,float direction,float seed) {
    p=rot(p,-direction)/size;
    if(length(p)>1.12)return;
    float a=atan2(p.y,p.x);
    float leaf=clamp(round(a/.521),-3.,3.);
    float2 v=rot(p,-.521*leaf);
    float h=1.-.049*leaf*leaf+.043*sin(leaf*419.+seed);
    float x=v.x/h;
    float saw=fract(x*17.);
    float width=(.014+.202*pow(saturate(sin(pi*pow(saturate(x),.944))),1.18))*
                (.9+.1*saw)*h*(1.-.048*abs(leaf));
    float edge=max(abs(v.y)-width,max(-x,x-1.));
    float3 lime=float3(.637,.824,.149);
    float3 color=mix(float3(.014,.243,.157),lime,
        saturate(.47+seed*.31+.22*cos(seed+leaf*5.4)+.16*sign(v.y)+.16*x));
    color*=.81+.21*cloud(float2(x,v.y)*6.);
    color+=float3(.97,.912,.279)*(.58*fall(.011,v.y)+.15*fall(.081,saw-.39));
    color+=.25*fall(.016,edge);
    ink(c,color,coverage(edge*size));
}
void branch(thread float4 &c,float2 p) {
    if(p.x<337.||p.y> -192.)return;
    float2 outer=float2(844,-527), joint=float2(674,-395),tip=float2(473,-308);
    float twig=min(segment(p,outer,joint)-4.2,segment(p,joint,tip)-2.5);
    twig=min(twig,segment(p,joint,float2(691,-271))-2.8);
    twig=min(twig,segment(p,float2(755,-460),float2(549,-472))-2.);
    ink(c,float3(.163,.18,.053),coverage(twig));
    ink(c,float3(.697,.56,.172),fall(.7,twig+1.2)*.68);
    for(int j=0;j<3;j++) {
        float2 hub=j==0?tip:j==1?float2(691,-271):float2(562,-472);
        float2 v=p-hub;
        if(length(v)>125.)continue;
        for(int k=0;k<5;k++) {
            float angle=float(k)*1.28+j*9.12;
            float2 point=float2(cos(angle),sin(angle))*(j==2?43.:34.);
            float seed=hash(float2(k+1,j+3));
            ink(c,float3(.492,.549,.158),coverage(segment(v,0.,point)-1.05));
            maple(c,v-point,47.+seed*34.,angle,seed*1.8-.51);
        }
    }
    maple(c,p-joint,93.,2.93,.5);
    maple(c,p-float2(755,-457),84.,.56,1.07);
    maple(c,p-float2(668,-395),56.,.12,.83);
}
float4 lilies(float2 p) {
    float4 c=0.;
    // A pair of asymmetric clusters lie on the water. The alpha channel is their occlusion.
    float2 q=p.x<0?p+float2(673,381):float2(690,388)-p;
    if(length(q)>426.)return c;
    float s=sign(p.x);
    pad(c,q+float2(145,-109),82.,.79);
    pad(c,q+float2(119,68),115.,.28);
    pad(c,q-float2(148,-124),84.,.57);
    pad(c,q-float2(76,30),72.,.14+s*.038);
    pad(c,q-float2(-58,149),88.,.93);
    pad(c,q-float2(-58,18),73.,.83);
    pad(c,q-float2(11,-99),48.,.3);
    pad(c,q-float2(249,-66),38.,.1);
    pad(c,q-float2(-38,260),48.,.4);
    if(p.x>0) {
        pad(c,q-float2(151,35),61.,.59);
        pad(c,q-float2(6,256),42.,.01);
        lotus(c,q-float2(184,13),37.);
    }
    lotus(c,q-float2(11,55),56.);
    return c;
}
}
kernel void buildSMKoi(uint2 id [[thread_position_in_grid]],Surface output [[texture(0)]]) {
    float2 p=(st(id,output)-.5)*float2(1600,1000);
    float sun=glow((p-float2(-514,264))*float2(.7,1.),319.)+.92*glow(p-float2(499,-352),326.);
    float shoal=smoothstep(.46,1.43,length(p/float2(802,550))+.18*noise(p*.008));
    float s=cloud(p*.005);
    float3 bed=mix(float3(.008,.07,.147),float3(.006,.435,.464),s*.62+.48*sun);
    bed+=garden::cobble(p)*(.08+shoal*shoal*.45)*(.58+sun);
    float reed=cloud(p*.016+8.);
    // Reflected summer cumulus and the lacy edges of an overhanging canopy.
    float2 u=p*float2(.0042,.0066)+float2(19.1,.92);
    float clouds=cloud(u+float2(1.,.08)*cloud(u*3.7));
    float curls=smoothstep(.29,.85,shoal)*smoothstep(.44,.65,clouds);
    float sky=clamp(.65-p.y*.001,0.,1.);
    float3 reflection=mix(float3(.043,.345,.57),float3(.513,.849,.946),sky);
    reflection=mix(reflection,float3(1.,1.,.897),.84*smoothstep(.60,.63,clouds));
    float canopy=smoothstep(.33,.78,shoal)*smoothstep(.36,.6,reed+.06*noise(p*.066));
    bed=mix(bed,reflection,curls*.77);
    bed=mix(bed,float3(.019,.178,.187)*(.77+.49*s),canopy*.74);
    float streak=abs(ridge(p*.017)-.33);
    bed+=float3(.29,.72,.54)*sun*shoal*.51*fall(.041,streak);
    float2 b=rot(p,-.17)*float2(.026,.068);
    float glint=glow((fract(b)-hash2(floor(b)))*float2(.67,1.),.14);
    bed+=float3(1,.884,.43)*sun*glint*step(.955,hash(floor(b)));
    float4 pads=garden::lilies(p);
    float2 k=(p.x<0?p+float2(653,385):p-float2(650,360));
    bed*=1.-.45*glow(k,236.);
    float4 shade=0.;
    garden::branch(shade,p-float2(18,36));
    bed*=1.-shade.a*.42;
    garden::branch(pads,p);
    put(output,id,bed*(1.-pads.a)+pads.rgb,pads.a);
}
