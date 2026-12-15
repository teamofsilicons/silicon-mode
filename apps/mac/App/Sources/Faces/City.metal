#include "Field.h"
using namespace field;
using namespace face;

namespace bluehour {
float3 gradient(float y) {
    float3 sky=mix(float3(.027,.039,.174),float3(.213,.189,.562),smoothstep(-520.,-269.,y));
    sky=mix(sky,float3(.97,.471,.594),smoothstep(-307.,-87.,y));
    return mix(sky,float3(1.,.694,.397),smoothstep(-145.,23.,y));
}
float3 cityBlock(float2 p,int j,float3 sky) {
    float depth=(float)j*.25;
    float width=31.+21.*j;
    float x=p.x+160.*j;
    float2 key=float2(floor(x/width),31.*j);
    float2 rnd=hash2(key);
    float u=fract(x/width)-.5;
    float ground=34.+j*117.;
    float height=66.+(99.+j*47.)*rnd.y+.071*abs(p.x);
    float halfw=.374+.115*rnd.x;
    float y=p.y-(ground-height);
    if(y< -57. || abs(u)>halfw)return sky;
    float3 shadow=mix(float3(.351,.232,.457),float3(.026,.044,.125),depth);
    shadow*=.82+.37*hash(key*.83);
    if(y<0.) {
        if(y> -13.-7.*depth && abs(u-.05)<.21)return shadow;
        if(rnd.x>.4&&abs(u+.1)*width<1.09)return shadow*.91;
        return sky;
    }
    float side=step(u,-.21+.25*rnd.y);
    float3 c=shadow*(1.-.38*side)+float3(.126,.038,.067)*exp(-y*.005)*step(.5,u+.19)*rnd.y;
    float2 scale=float2(3.4+depth*9.,4.7+depth*14.);
    float2 grid=float2(u*width,y)/scale;
    float2 local=fract(grid)-.5;
    float2 flat=floor(grid)+key*37.;
    float floorLight=hash(float2(flat.y,key.x));
    float light=hash(flat);
    float opening=step(abs(local.y),rnd.x>.68?.26:.16)*step(abs(local.x),.34);
    if(y>4. && light+floorLight*.33>.72) {
        float3 hue=mix(float3(.27,.542,.836),float3(1.,.645,.31),step(.43,hash(key+4.)));
        float3 bulb=hue*(.27+.36*light+.22*depth);
        c+=bulb*(.78*opening+.15*glow(local,.62))*(1.-side*.51);
    }
    if(rnd.x>.71)c+=float3(.07,.076,.112)*step(.47,local.y);
    if(rnd.y>.791 && abs(u-.242)<.021 && y<height*.41)c+=float3(.945,.327,.16);
    if(y<2.)c+=float3(.193,.095,.12);
    return mix(c,sky,pow(1.-depth,2.)*.49);
}
float3 tower(float3 c,float2 p) {
    float2 q=p-float2(637.,-289.);
    if(abs(q.x)>126. || q.y< -62. || q.y>381.)return c;
    float h=q.y;
    float width=2.6+max(h,0.)*.032+.00047*sq(max(0.,h-51.));
    float3 metal=float3(.184,.082,.186);
    float3 lamp=mix(float3(.99,.249,.062),float3(1.,.824,.537),step(.55,fract(h/39.)));
    c+=float3(.99,.144,.058)*.31*glow(q*float2(2.7,.41)-float2(0,68),94.);
    float x=abs(q.x);
    float cross=abs(fract(q.y/32.)-.5);
    float leg=abs(x-width);
    if(leg<1.5)c=metal;
    if(x<width && (abs(x/width-2.*cross)*width<1.2 || cross<.053)) c=metal+.3*lamp;
    if(leg<.94 || (h<75. && x<3.5))c=lamp;
    if(abs(h-105.)<8. && x<16.)c=metal+lamp*step(abs(h-102.),2.);
    if(abs(h-182.)<13. && x<33.)c=metal+lamp*step(abs(h-180.),6.)*(.33+.67*step(.31,fract(x*.18)));
    c+=float3(1.,.301,.075)*fall(9.,leg)*.17;
    return c;
}
}
kernel void buildSMNightShift(uint2 id [[thread_position_in_grid]],Surface output [[texture(0)]]) {
    float2 p=(st(id,output)-.5)*float2(1600,1000);
    float3 c=bluehour::gradient(p.y);
    float2 moon=p-float2(-425,-323);
    float x=p.x;
    c+=float3(.433,.388,.551)*(.42*glow(moon,119.)+.42*glow(moon,58.));
    float d=length(moon);
    float3 sat=float3(1.,.933,.814)-.175*step(.59,cloud(p*.073))-.062*noise(p*.2);
    c=mix(c,sat,coverage(d-41.));
    c+=step(.993,hash(floor(p*1.37)))*smoothstep(0.,1.,-p.y*.0024)*.9;
    // Separate banks of wind-sheared cloud, each catching the last warm rim of sunset.
    for(int i=0;i<3;i++) {
        float2 a=rot(p,.109+i*.067)*float2(.0025,.014)+float2(19.*i,73.);
        a.y+=noise(a*.41)*.96;
        float n=cloud(a)+.075*noise(a*17.);
        float density=n-.548-.24*abs(p.y+160.+i*73.)/224.;
        float3 sunset=mix(float3(.982,.354,.441),float3(.21,.169,.403),smoothstep(0.,.081,density));
        c=mix(c,sunset,(.54+.09*i)*smoothstep(-.02,.024,density));
        c+=float3(.73,.263,.17)*fall(.009,density)*smoothstep(-460.,-110.,p.y)*.47;
    }
    for(int j=0;j<3;j++){
        float floorY=-119.+49.*j+63.*cloud(float2(.007*x,13.*j));
        float hill=floorY+7.*noise(float2(.069*x,3.7*j))-.067*abs(x);
        if(p.y>hill)c=mix(c,float3(.278,.179,.425),.45+.189*j);
    }
    for(int i=0;i<5;i++){
        if(i==1)c=bluehour::tower(c,p);
        c=bluehour::cityBlock(p,i,c);
    }
    c+=float3(.164,.084,.192)*fall(57.,p.y-29.);
    // Overhead wires in the foreground, with bundled insulators and thin service lines.
    float2 q=p+float2(702.,108.);
    if(abs(q.x)<5.+.009*q.y && q.y> -76.)c=float3(.055,.043,.127);
    for(int j=0;j<3;j++){
        float w=43.-8.*j;
        float v=q.y+55.-28.*j;
        float sag=v-.142*q.x+.000114*sq(q.x)-13.;
        if(abs(q.x)<w&&abs(v)<2.2)c=float3(.061,.04,.116);
        if(abs(abs(q.x)-w*.65)<3.&&v> -13.&&v<1.)c=float3(.082,.052,.134);
        if(abs(sag)<1.4 && q.x<471.)c=float3(.05,.037,.114);
    }
    put(output,id,c);
}
