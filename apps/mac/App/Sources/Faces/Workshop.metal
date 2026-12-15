#include "Field.h"
using namespace field;
using namespace face;

// Pinhole camera. Radiance is evaluated at the first surface along each ray.
// The plane through z=0 is shared with the live display. Positive y points down.
namespace industrial {
enum Material {
    sky, ash, wall, ceramic, plastic, cream, rubber, graphite, keycap, coral,
    fabric, orange, bulb, steel, groove, mouse, coffee, sleeve, blackKey, driver, pad, paper, blue
};
constant float3 camera=float3(0,-510,2030);
constant float3 lamp=float3(-637,-123,8);
constant float3 center=float3(0,-121,-114);
constant float3 speaker=float3(619,19,-31);
constant float3 board=float3(-36,169,357);
constant float3 mug=float3(-463,129,393);
constant float3 sun=float3(-.6316,-.6802,.3725);
inline float block(float3 p,float3 b,float r) {
    float3 d=abs(p)-b+r;return length(max(d,0.))+min(0.,max(d.x,max(d.y,d.z)))-r;
}
inline float cyl(float3 p,float r,float h,float bevel=0.) {
    float2 d=abs(float2(length(p.xz),p.y))-float2(r,h)+bevel;
    return min(0.,max(d.x,d.y))+length(max(d,0.))-bevel;
}
inline void add(thread float2 &a,float d,int m) {if(d<a.x)a=float2(d,m);}
inline float3 typing(float3 p) {
    p-=board;
    p.yz=rot(p.yz,.068);
    return p;
}
// 15-unit compact keyboard. Caps use the nearest switch in a staggered row.
// The geometry and legend use the same local origin and key width.
struct Key {
    float3 q;
    float halfWidth;
    int row;
    int col;
    int finish;
};
Key switchAt(float3 b) {
    int row=clamp(int(round(b.z/45.))+2,0,4);
    float left=0., width=1.;
    float x=clamp(b.x/36.+7.5,0.,14.999);
    int col=0;
    if(row==4) {
        const float edges[10]={0.,1.,2.,3.5,9.5,11.,12.,13.,14.,15.};
        for(int i=1;i<9;i++) if(x>=edges[i])col=i;
        left=edges[col];
        width=edges[col+1]-left;
    } else {
        const float first[4]={1.,1.5,1.75,2.25};
        const float last[4]={2.,1.5,2.25,2.75};
        float start=first[row],end=15.-last[row];
        if(x<start) width=start;
        else {
            left=min(end,start+floor(x-start));
            col=1+int(left-start);
            if(x>=end)width=last[row];
        }
    }
    float3 q=b-float3((left+width*.5-7.5)*36.,-13.,(row-2)*45.);
    int m=(row==0 && col==0)||(row==2 && col==12)?coral:
          (row==4 && col==3)?keycap:(col==0||row==0||row==4||left+width>=15.)?blackKey:keycap;
    return Key{q,width*18.-1.72,row,col,m};
}

// Small screen-printed legends. Uppercase, numbers, punctuation and control symbols.
constant uchar legend[][7]={
    {0,0,0,0,0,0,0},
    {14,17,17,31,17,17,17}, {30,17,17,30,17,17,30}, {15,16,16,16,16,16,15},
    {30,17,17,17,17,17,30}, {31,16,16,30,16,16,31}, {31,16,16,30,16,16,16},
    {15,16,16,23,17,17,15}, {17,17,17,31,17,17,17}, {14,4,4,4,4,4,14},
    {7,2,2,2,2,18,12}, {17,18,20,24,20,18,17}, {16,16,16,16,16,16,31},
    {17,27,21,21,17,17,17}, {17,25,25,21,19,19,17}, {14,17,17,17,17,17,14},
    {30,17,17,30,16,16,16}, {14,17,17,17,21,18,13}, {30,17,17,30,20,18,17},
    {15,16,16,14,1,1,30}, {31,4,4,4,4,4,4}, {17,17,17,17,17,17,14},
    {17,17,17,17,17,10,4}, {17,17,17,21,21,21,10}, {17,17,10,4,10,17,17},
    {17,17,10,4,4,4,4}, {31,1,2,4,8,16,31},
    {14,17,19,21,25,17,14}, {4,12,4,4,4,4,14}, {14,17,1,2,4,8,31},
    {30,1,1,14,1,1,30}, {2,6,10,18,31,2,2}, {31,16,16,30,1,1,30},
    {14,16,16,30,17,17,14}, {31,1,2,4,8,8,8}, {14,17,17,14,17,17,14},
    {14,17,17,15,1,1,14}, {0,0,0,31,0,0,0}, {0,0,31,0,31,0,0},
    {0,4,8,31,8,4,0}, {0,4,2,31,2,4,0}, {14,8,8,8,8,8,14},
    {14,2,2,2,2,2,14}, {16,16,8,4,2,1,1}, {0,4,0,0,4,4,8},
    {4,4,8,0,0,0,0}, {0,1,5,9,31,8,4}, {4,14,21,4,4,4,4},
    {0,0,0,0,4,4,8}, {0,0,0,0,0,4,4}, {1,1,2,4,8,16,16},
    {4,4,4,4,21,14,4}, {0,4,10,17,0,0,0}, {10,10,31,10,31,10,10}
};
constant uchar layout[5][14]={
    {0,28,29,30,31,32,33,34,35,36,27,37,38,39},
    {40,17,23,5,18,20,25,21,9,15,16,41,42,43},
    {47,1,19,4,6,7,8,10,11,12,44,45,46,0},
    {47,26,24,3,22,2,14,13,48,49,50,47,0,0},
    {52,0,53,0,53,39,51,47,40,0,0,0,0,0}
};
inline float3 mouseSpace(float3 p) {
    float3 q=p-float3(381,183,371);
    q.xz=rot(q.xz,-.069);
    return q;
}
float2 scene(float3 p) {
    float2 hit=float2(192.-p.y,ash);
    add(hit,p.z+554.,wall);
    if(p.z<114.) {
        float3 z=p-center;
        // Two halves of an injection-moulded shell and the recessed, chamfered glass.
        float shell=block(z,float3(496,293,111),31.);
        float cut=block(z-float3(0,0,112),float3(451,254,26),20.);
        add(hit,max(shell,-cut),cream);
        add(hit,block(z-float3(0,0,93),float3(449,253,7),6.),rubber);
        add(hit,block(z+float3(0,0,240),float3(402,238,154),44.),graphite);
        add(hit,block(p-float3(0,177,-131),float3(357,15,135),9.),graphite);
        add(hit,block(p-float3(0,168,-121),float3(348,11,125),7.),rubber);
        if(abs(z.y-274.)<56. && z.z>60.) {
            float3 b=z-float3(0,270,112);
            float3 slot=b+float3(370.,0,0);
            slot.x-=clamp(round(slot.x/8.),-8.,8.)*8.;
            add(hit,block(slot,float3(1.97,8.7,1.6),1.),groove);
            add(hit,block(b-float3(403,0,0),float3(27,9,2),1.9),graphite);
            add(hit,block(b-float3(391,0,3),float3(12,6,3),2.),coral);
            add(hit,cyl((b-float3(355,0,1)).xzy,3.4,2.,1.),bulb);
        }
    } else add(hit,p.z-2.,cream);
    // Low-profile key switches. Map each point to the closest key before querying
    // its rounded cap, so the cost is independent of how many switches are present.
    float3 b=typing(p);
    add(hit,block(b-float3(0,9.,0),float3(279,13.,127),7.),plastic);
    add(hit,block(b-float3(0,-3,0),float3(272,4.,120),3.),rubber);
    Key key=switchAt(b);
    float cap=block(key.q,float3(key.halfWidth+.13*key.q.y,9.8,20.35+.133*key.q.y),3.5);
    add(hit,cap,key.finish);

    // Woven desk pad, a gently asymmetric mouse and its braided cord.
    float3 m=mouseSpace(p);
    float mat=rect(p.xz-float2(385,362),float2(109,132),13.);
    add(hit,max(mat,abs(p.y-190.)-2.),pad);
    if(p.x>175. && p.x<560. && p.z<625.) {
        float2 scaled=m.xz/float2(51.+m.z*.033,94.);
        // Superelliptical shell, flattest at the buttons. Follow the same footprint
        // around the bottom trim so the feet cannot poke through the shell.
        float rim=sqrt(length(scaled*scaled));
        float top=(length(float2(rim,(m.y+3.)/36.))-1.)*33.;
        add(hit,max(top,m.y+.5),mouse);
        add(hit,max(43.*(rim-.97),abs(m.y-2.)-3.),rubber);
        float3 scroll=m+float3(0,33,31);
        add(hit,cyl(scroll.yxz,10.,4.1,1.6),graphite);
        if(p.z<304.) {
            float u=clamp((p.z-16.)/278.,0.,1.);
            float x=273.+114.*u+72.*sin(u*pi);
            float y=187.-12.*u*u;
            float3 cord=float3(p.x-x,p.y-y,p.z-clamp(p.z,2.,296.));
            add(hit,(length(cord)-3.)*.61,graphite);
        }
    }
    float3 s=p-speaker;
    add(hit,block(s,float3(83,162,102),13.),graphite);
    add(hit,block(s-float3(0,0,101),float3(77,155,5),4.5),fabric);
    add(hit,block(s-float3(0,167,0),float3(67,6,87),3.),rubber);
    if(abs(s.x)<128. && s.z>65.) {
        for(int i=0;i<2;i++){
            float3 driverPos=s-float3(0,i==0?49.:-81.,107.);
            float r=i==0?62.:32.;
            add(hit,cyl(driverPos.xzy,r,4.,2.),driver);
        }
    }
    float3 a=p-lamp;
    add(hit,cyl(a-float3(0,301,0),101.,13.,9.),orange);
    add(hit,cyl(a-float3(0,281,0),42.,12.,9.),orange);
    add(hit,cyl(a-float3(0,134,0),12.,144.,3.),steel);
    float3 head=a+float3(0,19,0);
    float dome=max(length(head*float3(1,1.05,1))-131.,head.y);
    add(hit,dome,orange);
    add(hit,cyl(head,131.,7.,3.),orange);
    add(hit,cyl(head-float3(0,8,0),121.,3.,2.),bulb);
    add(hit,length(a-float3(0,1,0))-24.,bulb);

    float3 cup=p-mug;
    float body=cyl(cup,60.,62.,9.);
    body=max(body,-cyl(cup+float3(0,44.,0),53.,44.,5.));
    add(hit,body,ceramic);
    add(hit,cyl(cup+float3(0,50,0),52.9,1.),coffee);
    float3 handle=cup+float3(60,0,0);
    add(hit,length(float2(length(handle.xy)-33.,handle.z))-8.7,ceramic);
    // A pile of records and a fabric-bound notebook beside the speaker.
    float3 book=p-float3(613,182,211);
    for(int i=0;i<3;i++) {
        float3 v=book+float3(0,i*19.,0);
        v.xz=rot(v.xz,(float(i)-1.)*.14);
        add(hit,block(v,float3(104,8.5,69),2.4),i==0?blue:i==1?paper:coral);
        add(hit,block(v-float3(0.,0,68.),float3(98.,5.,1.5),1.),sleeve);
    }
    return hit;
}
float3 normalAt(float3 p) {
    float2 h=float2(.34,-.34);
    return normalize(h.xyy*scene(p+h.xyy).x+h.yyx*scene(p+h.yyx).x+
                     h.yxy*scene(p+h.yxy).x+h.xxx*scene(p+h.xxx).x);
}
float shade(float3 p,float3 dir) {
    float t=2.5;
    float vis=1.;
    for(int i=0;i<15;i++){
        float d=scene(p+dir*t).x;
        vis=min(vis,3.2*d/t);
        t+=clamp(d,2.5,124.);
        if(vis<.008||t>660.)break;
    }
    return saturate(vis);
}
// Oak pores and darker latewood follow the cut of each plank. The knots deflect the
// fibres themselves, so the grain stays coherent across the lit and shadowed areas.
float3 timber(float2 p) {
    float plank=floor((p.y+60.)/185.);
    float2 v=float2(p.x,fract((p.y+60.)/185.)*185.);
    float seed=hash(float2(plank,12.77));
    v.x+=734.*seed;
    float2 knot=float2(fract(v.x/407.)-.5,(v.y-46.-81.*seed)/140.);
    float k=length(knot*float2(1.83,2.7));
    float distress=cloud(v*float2(.012,.062));
    float2 g=v;
    g.y+=6.7*sin(.009*v.x+plank)+.028*v.x+7.*noise(v*.013)+9.4*sign(knot.y)*fall(.6,k)*(1.-fall(.044,knot.y));
    float longCut=noise(g*float2(.006,.155));
    float ring=g.y*.43+2.2*longCut+1.28*distress;
    float grain=.51+.43*longCut+.39*cloud(g*float2(.027,.39))+.16*seed;
    grain-=.158*pow(.5+.5*sin(ring),5.);
    grain-=.13*fall(.62,k)*(.65+.57*sin(65.*k));
    grain-=.33*fall(.136,k);
    grain+=.31*(noise(g*float2(.14,.94))-.5);
    grain+=.067*(hash(floor(p*1.74))-.5);
    grain*=1.-.47*fall(.96,min(v.y,185.-v.y));
    return mix(float3(.209,.072,.025),float3(.402,.208,.083),distress)*max(.26,grain);
}

float3 surface(float3 p,float3 n,float3 ray,int m) {
    float3 v=-ray;
    float3 base=float3(.713,.656,.532);
    float2 uv=p.xy+float2(.23,.73)*p.z;
    float rough=noise(uv*1.57);
    float mottling=cloud(uv*.079);
    float dust=grain(floor(uv*1.85));
    float pores=smoothstep(.73,.86,rough);
    float shine=.16, hardness=48.;
    if(m==ash) {
        base=timber(p.xz);
        shine=.123;hardness=35.;
    }
    if(m==wall) {
        float slats=fract((p.y-.325*p.x)*.009);
        float blind=smoothstep(.038,.29,slats)*(1.-smoothstep(.71,.996,slats));
        float lit=(1.-smoothstep(-370.,870.,p.x))*blind;
        float3 paint=float3(.031,.048,.097)+.13*glow(p.xy-float2(666,-282),503.)*float3(.39,.61,.9);
        paint+=float3(.296,.156,.082)*lit+float3(.669,.243,.063)*glow((p.xy-lamp.xy)*float2(.73,1.),318.);
        return paint*(.84+.29*mottling+.158*dust)+.032*(rough-.5);
    }
    if(m==cream||m==plastic||m==mouse){
        float3 d=p-center;
        base=m==cream?float3(.689,.621,.491):float3(.754,.692,.579);
        float wear=cloud((uv+float2(191.,29.))*.018);
        base*=.85+.17*mottling+.1*wear+.11*dust-.117*pores;
        hardness=26.;shine=.151;
        if(m==cream) {
            float gap=abs(rect(d.xy,float2(486,283),26.));
            base*=1.-.37*fall(.72,gap);
            base*=1.-.29*fall(2.87,abs(d.z-38.));
            base*=1.-.12*fall(9.,abs(d.y-261.));
            // Recessed brightness and contrast wheels in the bottom edge of the case.
            for(int i=0;i<2;i++){
                float2 dial=d.xy-float2(286.+26.*i,271.);
                float r=length(dial);
                base=mix(base,float3(.038,.025,.017),coverage(r-9.3));
                float rib=.048*sin(atan2(dial.y,dial.x)*24.);
                base=mix(base,float3(.571,.526,.413)*(.86+rib-.043*dial.y),coverage(r-7.2));
                base*=1.-.85*coverage(segment(rot(dial,.46-.87*i),{0,-3.4},{0,-6.4})-.86);
            }
        }
        if(m==mouse){
            float3 q=mouseSpace(p);
            float seam=min(abs(q.x)+max(q.z-1.,0.),abs(q.z-1.+q.x*q.x*.004));
            float slot=rect(q.xz+float2(0,31),float2(6.,13.),5.);
            base*=1.-.91*max(coverage(seam-.95),coverage(slot));
            base*=1.-.54*fall(.86,q.y+9.);
            base*=float3(.88,.904,.88);
        }
    }
    if(m==pad) {
        float2 q=p.xz-float2(385,362);
        float border=rect(q,float2(103,126),9.);
        float stitch=step(.26,fract((abs(q.x)+abs(q.y))*.19))*fall(.82,border);
        float weave=sin(q.x*3.03)*sin(q.y*2.4);
        base=float3(.038,.046,.052)*(.91+.28*mottling+.26*dust+.16*weave+.83*stitch);
        shine=.023;
    }
    if(m==rubber||m==groove){base=float3(.009,.008,.01);shine=.037;}
    if(m==graphite){
        base=float3(.043,.046,.068)*(.84+.21*mottling+.22*dust);
        shine=.091;
        if(p.z>310.){
            float3 wheel=mouseSpace(p);
            base*=.85+.43*cos(2.36*wheel.z);
            shine=.035;
        }
    }
    if(m==keycap)base=float3(.7,.653,.55)*(.96+.085*dust);
    if(m==blackKey)base=float3(.076,.09,.119)*(.98+.12*dust);
    if(m==coral){base=float3(.717,.089,.028);shine=.17;}
    if(m==fabric){
        float2 q=fract((p-speaker).xy*.31)-.5;
        base=float3(.067,.061,.058)*(.31+.66*smoothstep(.21,.39,length(q))+.12*dust);shine=.025;
    }
    if(m==orange){
        base=float3(.914,.13,.021)*(.92+.13*mottling+.093*dust);
        shine=.49;hardness=97.;
        float band=(p-lamp).y;
        base*=1.-.52*fall(1.18,band+26.5);
        base*=1.-.58*fall(.85,band-308.);
    }
    if(m==ceramic){
        float3 q=p-mug;
        float2 glaze=float2(atan2(q.x,q.z)*61.,q.y);
        float blue=noise(glaze*.075);
        float speckle=smoothstep(.72,.88,noise(glaze*.82));
        float3 clay=float3(.524,.317,.201);
        float3 enamel=mix(float3(.014,.052,.063),float3(.058,.186,.182),blue);
        base=mix(enamel,clay,smoothstep(51.,52.5,q.y+1.25*blue));
        base=mix(base,float3(.81,.682,.49),smoothstep(59.,61.,-q.y+1.26*blue));
        base*=1.-.69*speckle-.12*pores;
        base*=.93+.07*sin(q.y*.79+blue);
        shine=.42;hardness=78.;
    }
    if(m==steel){base=float3(.134,.117,.111);shine=1.;hardness=81.;}
    if(m==paper||m==blue||(m==coral && p.x>492.)) {
        float2 q=p.xz-float2(613,211);
        q=rot(q,(m==coral?.14:m==blue?-.14:0.));
        base=m==coral?float3(.451,.064,.019):m==blue?float3(.04,.087,.165):float3(.535,.445,.302);
        base*=.82+.35*dust+.26*mottling-.31*fall(1.3,q.x+93.);
        if(m==coral){
            float band=abs(q.x-77.);
            base=mix(base,float3(.128,.026,.012),coverage(band-6.));
            base+=.11*fall(.76,abs(band-5.));
            base*=1.-.34*fall(.77,rect(q,float2(96,61),1.7));
            base*=1.-.43*fall(.89,rect(q+float2(15,13),float2(42,19),1.7));
        }
        shine=.038;
    }
    if(m==sleeve){base=float3(.64,.548,.409)*(.876+.101*sin(p.y*3.+.72*mottling)+.18*dust);shine=.018;}
    if(m==coffee){
        float2 q=(p-mug).xz;
        float r=length(q);
        float crema=smoothstep(43.,53.,r+4.6*mottling);
        base=float3(.026,.004,.001)+float3(.34,.134,.034)*crema*(.48+.77*rough);
        base+=float3(.22,.11,.061)*fall(.66,r-51.);
        shine=.177;
    }
    if(m==bulb)return float3(1.,.973,.658);
    if(m==driver) {
        float2 q=p.xy-speaker.xy;
        float r=length(q-float2(0,q.y> -24.?49.:-81.))/(q.y> -24.?62.:32.);
        float h=atan2(q.y-(q.y> -24.?49.:-81.),q.x);
        base=float3(.021,.019,.023)+float3(.69,.592,.392)*fall(.025,r-.961);
        base+=.007*sin(149.*r)+.029*dust;
        base+=.13*fall(.047,r-.81)*(.7+.49*sin(h));
        base+=.089*fall(.027,r-.342)*(.57-.52*sin(h));
        base+=.117*glow(float2(r-.171,h+1.84)*float2(1.,.21),.13);
        base+=.134*fall(.188,r-.58)*(.74+.69*cos(h));
        base*=1.-.59*fall(.019,r-.746);
        base*=1.-.41*fall(.021,r-.89);
        float bolt=length(float2(fract(h*6./tau)-.5,(r-.903)*.82));
        base=mix(base,float3(.005,.005,.006),coverage(bolt-.034,.008));
        base+=.093*fall(.008,bolt-.034);
        shine=.052;
    }
    if(m==keycap||m==coral||m==blackKey) {
        float3 k=typing(p);
        if(abs(k.z)<122. && abs(k.x)<281. && n.y<-.85) {
            Key cap=switchAt(k);
            float2 u=(cap.q.xz+float2(cap.halfWidth-10.,-1.))/float2(1.48,2.27)+float2(2.5,3.5);
            int2 cell=int2(floor(u));
            if(all(cell>=0)&&all(cell<int2(5,7))) {
                uint bits=legend[layout[cap.row][cap.col]][cell.y];
                if((bits & (16u>>cell.x))!=0)base=m==keycap?float3(.014,.011,.015):float3(.89,.833,.691);
            }
        }
    }
    // Roughness varies in object space so small specular highlights break up with
    // the grain. The contact shadow uses the undisturbed surface normal.
    shine*=.83+.37*mottling+.194*dust;
    if(m==ash||m==pad) {
        float3 q=mouseSpace(p);
        float mouseShadow=length(q.xz/float2(52,91));
        float paperShadow=rect(p.xz-float2(625,212),float2(109,72),9.);
        float boardShadow=rect(p.xz-board.xz,float2(280,129),12.);
        float cupShadow=length(p.xz-mug.xz)-57.;
        float contact=min(min(paperShadow,boardShadow),min(cupShadow,(mouseShadow-1.)*57.));
        float penumbra=glow((p.xz-mug.xz-float2(48,17))*float2(.68,1.),72.);
        base*=1.-.67*fall(12.,max(0.,contact))-.18*penumbra;
    }
    float3 lightPos=lamp+float3(0,15.,12.);
    float3 l=lightPos-p;
    float warm=1./(1.+sq(length(l)/218.));
    float3 key=normalize(l);
    float3 fill=normalize(float3(.63,-.27,.686));
    float3 rim=normalize(float3(.25,-.67,-.65));
    float occ=0.;
    for(int i=1;i<=4;i++){
        float d=3.14*float(i*i);
        occ+=saturate(1.-scene(p+n*d).x/d)*.205;
    }
    float ao=sq(saturate(1.-occ));
    float vis=shade(p+n*1.2,sun);
    float3 bounce=float3(.315,.301,.333)*(.59-.27*n.y+.17*n.z);
    bounce+=float3(.291,.12,.037)*saturate(n.y);
    bounce+=float3(.223,.308,.464)*saturate(dot(fill,n));
    bounce+=float3(.247,.306,.548)*saturate(dot(rim,n));
    float3 illumination=ao*bounce+float3(.83,.614,.385)*saturate(dot(sun,n))*vis;
    illumination+=float3(1.37,.555,.132)*warm*(.27+1.76*saturate(dot(n,key)))*ao;
    if(m==orange)illumination+=float3(.22,.15,.06);
    if(m==ash||m==ceramic||m==cream||m==mouse||m==keycap||m==blackKey) {
        float3 dir=normalize(float3(0,-121,0)-p);
        illumination+=float3(.083,.138,.246)*saturate(dot(dir,n))*ao;
    }
    float3 c=base*illumination;
    float f=pow(1.-saturate(dot(v,n)),3.);
    float strength=m==steel?.005:m==ceramic?.019:m==orange?.011:.041;
    float3 ref=reflect(ray,normalize(n+strength*float3(rough-.5,dust,mottling-.52)));
    float spec=pow(saturate(dot(ref,sun)),hardness*.45);
    c+=shine*float3(.89,.761,.591)*spec*vis;
    c+=shine*float3(1.,.61,.266)*pow(saturate(dot(ref,key)),hardness*.6)*warm;
    c+=shine*float3(.423,.501,.707)*pow(saturate(dot(ref,fill)),hardness*.32)*ao;
    c+=float3(.445,.537,.689)*f*ao*(.17+.49*shine);
    if(m==orange||m==steel||m==ceramic||m==coffee){
        float2 window=float2(ref.x+.548,ref.y+.43);
        c+=float3(.869,.847,.763)*coverage(rect(window,float2(.144,.244),.018),.021)*.61*step(.16,ref.z)*(1.-.84*fall(.022,window.x));
        float panel=fall(.26,ref.y+.09)*smoothstep(-.17,.32,ref.z);
        c+=float3(.88,.686,.42)*fall(.037,ref.x-.78)*.33*panel;
        c+=float3(.43,.387,.391)*fall(.126,ref.x-.81)*.19*panel;
        c+=float3(.37,.62,.95)*glow(ref.xy+float2(.67,.23),.156)*.39;
    }
    if(m==ash) {
        c+=float3(1.,.415,.139)*.46*glow((p.xz-lamp.xz)*float2(1.,.46),187.)*ao;
        c+=float3(.129,.247,.305)*glow((p.xz-float2(0,22))*float2(.25,1.),145.)*ao;
    }
    if(m==ash)c*=.42+.58*smoothstep(-554.,-301.,p.z);
    return saturate(sqrt(max(c*.825,0.))*1.06-.041+.041*dust+.029*(rough-.5));
}
float3 rayColor(float2 plane) {
    float3 ray=normalize(float3(plane,0)-camera);
    float distance=(camera.z-660.)/(-ray.z);
    float3 p=0.;
    int id=0;
    for(int i=0;i<82;i++) {
        p=camera+distance*ray;
        float2 h=scene(p);
        id=int(h.y);
        if(h.x<.125)break;
        distance+=h.x;
        if(p.z< -553.8){id=wall;break;}
    }
    if(id==sky)return float3(.1,.12,.17);
    float3 n=normalAt(p);
    float3 c=surface(p,n,ray,id);
    c+=float3(1.,.487,.173)*(.079*glow(plane-lamp.xy,214.)+.205*glow(plane-lamp.xy,52.));
    return c;
}
}
kernel void buildSMDesk(uint2 id [[thread_position_in_grid]],Surface output [[texture(0)]]) {
    float2 p=(st(id,output)-.5)*float2(2000,1000);
    // Avoid marching rays through the live monitor area.
    float3 c=float3(.015,.018,.027);
    if(rect(p+float2(0,121),float2(435,243),18.)>0.)c=industrial::rayColor(p);
    c*=1.-.26*smoothstep(.63,1.23,length(p/float2(921,669)));
    put(output,id,c);
}
