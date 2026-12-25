#include "SceneTypes.h"
using namespace face;

namespace orrery {
constant float3 warm=float3(1.,.82,.61);
constant float3 blue=float3(.34,.66,1.);

float3 galaxy(float2 P, Frame f, Tex sky) {
    float t=f.stats.x;
    float3 bg=float3(.003,.006,.012);
    if(f.flags.y>0) {
        float2 uv=coverUV(P,f);
        bg+=sky.sample(sampleLinear,uv).rgb*float3(.78,.93,1.13);
        // Fine stars stay at native resolution, with parallax only on the closest layer.
        for(int i=0;i<2;i++) {
            float s=i==0?16.:103.;
            float2 p=P+float2(15.*sin(.023*t),7.*cos(.028*t))*i;
            p.x+=s*hash(float2(floor(p.y/s),79.));
            float2 cell=floor(p/s), rand=hash2(cell);
            float2 flicker=hash2(cell+54.9);
            float2 q=p-(cell+.12+.76*rand)*s;
            float magnitude=pow(flicker.x,i==0?3.:6.);
            float3 color=mix(blue,warm,flicker.y);
            float sharp=max(.36,f.display.y/f.display.w*.6);
            float bright=glow(q,sharp+.43*magnitude)+.095*glow(q,2.3);
            if(i==1) {
                bright+=.48*glow(q*float2(.2,2),1.5)+.51*glow(q*float2(2,.2),1.5)+.16*glow(q,9.);
                bright*=1.1;
            }
            bg+=color*bright*magnitude;
        }
    }
    bg+=float3(.012,.025,.053)*glow(P+float2(126,150),430.);
    return bg;
}

float3 gas(float3 n, float3 polar, float t) {
    // Tangential coordinates on the rotating sphere. Different latitudes drift independently.
    float latitude=dot(n,polar);
    float angle=atan2(n.x,n.z)+.036*t+.09*sin(latitude*16.)+t*.0007*cos(latitude*23.);
    float2 uv=float2(angle,latitude);
    float2 v=uv*float2(6,17);
    float w=noise(v)+.49*noise(v*2.7)+.23*noise(v*6.3)+.14*noise(v*13.);
    float y=latitude+.019*w+.005*sin(28.*angle+20.*latitude);
    float oval=length((uv-float2(.37,.323))*float2(.37,1.));
    y+=.037*sin(oval*71.)*fall(.14,oval);
    float band=.44+.23*sin(y*19.)+.09*sin(y*47.)+.052*sin(y*160.)+.031*sin(y*244.);
    band+=.08*noise(float2(y*330.,angle*7.));
    float3 stripe=mix(float3(.19,.26,.39),float3(.98,.71,.48),smoothstep(.03,.63,band));
    stripe=mix(stripe,float3(1,.93,.83),smoothstep(.41,.86,band));
    stripe=mix(stripe,float3(.77,.32,.136),.75*fall(.071,oval));
    return stripe*(.845+.18*w);
}

float3 planet(float3 bg,float2 P,Frame f) {
    float t=f.stats.x;
    float R=f.style.z;
    float2 p=rot(P,.228)/R;
    float tilt=f.style.y, sn=sin(tilt), cs=cos(tilt);
    float3 plane=float3(0,-sn,cs);
    float3 L=normalize(float3(-.79,-.58,-.075));
    float r=length(p);
    float z=sqrt(saturate(1.-r*r));
    float3 hit=float3(p,z);
    float3 n=normalize(hit);
    float illumination=dot(n,L);
    float spec=saturate(dot(n,normalize(L+float3(0,0,1))));
    float sunrise=glow(p+float2(.812,.596),.57);
    float3 c=bg;
    c+=warm*(.121*sunrise+.53*fall(.029,r-1.)*sunrise+.16*fall(.15,r-1.)*sunrise);
    c+=blue*.096*fall(.062,r-1.);
    if(r<1.005) {
        float3 base=gas(n,plane,t);
        float direct=pow(smoothstep(-.13,.96,illumination),.48);
        float indirect=.046+.085*pow(saturate(n.y),2.);
        float3 col=base*(direct*float3(1.24,1.22,1.19)+blue*indirect);
        col+=float3(.014,.028,.052)+blue*.098*pow(1.-z,3.);
        col+=mix(blue,warm,.8)*pow(1.-z,4.)*(.09+.9*direct);
        col+=warm*(.03*pow(spec,20.)+.18*sunrise*fall(.05,1.-r));
        c=mix(c,col,coverage(r-1.,.0026));
    }
    return c;
}
}

// Extrude a thin ribbon along the same projected ellipse used by SatelliteOrbit.
// This draws only the narrow path, even when six orbits span a 6K display.
vertex Vertex orbitPathVertex(uint id [[vertex_id]],uint instance [[instance_id]],
                              constant Frame &f [[buffer(0)]],constant Quad *objects [[buffer(1)]]) {
    uint index=instance+1;
    float4 orbit=objects[index].marker;
    float anomaly=float(id/2)*tau/256.;
    float2 point=float2(cos(anomaly),sin(anomaly));
    float2 projected=orbit.xy*(point-float2(orbit.w,0.));
    float2 normal=normalize(point/orbit.xy);
    float across=(id&1?1.:-1.)*6.;
    float2 xy=rot(projected+normal*across,orbit.z);
    return Vertex{float4(xy*float2(2.,-2.)/f.display.xy,0.,1.),float2(across,anomaly),index};
}

fragment float4 SMOrbitPath(Vertex vin [[stage_in]],constant Frame &f [[buffer(0)]],
                            constant Quad *objects [[buffer(1)]]) {
    Quad a=objects[vin.index];
    float across=vin.point.x, anomaly=vin.point.y;
    float depth=sin(anomaly);
    float2 p=(vin.position.xy/f.display.zw-.5)*f.display.xy;
    if(depth<0. && length(p)<f.style.z) return 0.;
    // Dim the far limb. The small illuminated wake is measured along the ellipse,
    // so it wraps through the ascending node without a jump or a straight tangent.
    float lag=fract((a.detail.z-anomaly)/tau)*tau;
    float wake=exp(-lag*2.8)*a.motion.w;
    float w=max(.38, .55*f.display.y/f.display.w);
    float line=fall(w,across)*min(1.,.66/w);
    float light=(.39+.085*depth+.47*wake)*(.69+.31*a.motion.w);
    float3 tint=mix(a.tint.rgb,float3(.73,.844,.97),.41-.29*wake);
    return solid(tint,saturate(light*(line+(.078+.16*wake)*fall(2.5,across))));
}


namespace orrery {
// Blend all three tangent projections to keep continents from collapsing into
// streaks as the body turns toward the light.
float relief(float3 point,float3 w) {
    return dot(w,float3(noise(point.yz),noise(point.zx),noise(point.xy)));
}
float3 terrain(float3 n,Quad a) {
    // Rotate the sample location in 3D, so features cross the limb without a UV seam.
    float3 point=n;
    float variant=a.tag.w;
    point.xy=rot(point.xy,.36*variant-.27);
    point.xz=rot(point.xz,.095*a.motion.x+variant);
    float3 w=point*point;
    float3 loc=point*4.8+float3(7.23,19.47,3.61)*variant;
    float2 uv=loc.xy+point.z*float2(1.1,-1.47);
    float f=relief(loc,w)+.48*relief(loc*2.7,w)+.21*relief(loc*5.3,w)+.094*relief(loc*11.3,w);
    float3 tint=a.tint.rgb;
    float3 stone=mix(tint,float3(.99,.918,.829),.42);
    if(variant==0. || variant==5.) {
        // Volcanic basalt and brighter mineral shelves.
        float crust=smoothstep(.54,.96,f);
        float lava=fall(.037,f-.67);
        return stone*(.47+.71*crust)+tint*(.31*lava);
    }
    if(variant==1. || variant==4.) {
        // Reflected sunlight off sea ice, with a second, faster cloud layer.
        float ice=smoothstep(.76,.96,abs(point.y)+.41*(f-.62));
        float ocean=smoothstep(.66,.91,f);
        float cloud=relief(loc*float3(1.,2.3,1.)+float3(.19*a.motion.x,4.,0.),w);
        float3 water=mix(float3(.028,.133,.269),tint,ocean);
        return mix(water,float3(.897,.951,.997),saturate(ice+smoothstep(.63,1.,cloud)*.71));
    }
    if(variant==3.) {
        float y=point.y+.053*f;
        float streak=.49+.21*sin(y*28.)+.12*cos(y*53.)+.19*f;
        return mix(tint*.35,float3(.951,.801,.978),streak);
    }
    float2 cell=floor(uv);
    float2 crater=hash2(cell);
    float2 offset=fract(uv)-.31-.38*crater;
    float rim=length(offset)-(.09+.19*crater.x);
    float pit=dot(offset,float2(.71,.71))*fall(.068,rim)*1.8-.25*coverage(rim,.066);
    return stone*(.48+.51*f+pit);
}

float4 signature(float2 q,Quad a,Frame f,Tex atlas) {
    float4 c=0.;
    float3 dark=float3(.006,.009,.019);
    float3 tint=signal(a);
    // Fixed local offset. The mark straddles the lower limb like a small mission
    // patch and is occluded along with the satellite on the far side.
    ink(c,dark,.84*glow(q,22.));
    disc(c,q,17.,dark);
    ink(c,tint,.72*coverage(abs(length(q)-17.)-.76));
    over(c,mark(atlas,a,q,29.));
    if(a.tag.z>0.) {
        float2 state=q-float2(14.,12.);
        disc(c,state,8.,dark);
        ink(c,tint,stamp(state*1.17,a));
    }
    if(f.flags.x>0.) {
        float2 label=q-float2(0.,30.);
        ink(c,dark,.76*glow(label*float2(.283,1.),12.));
        ink(c,dark,title(atlas,a,label-float2(0,1.47),131.).a);
        over(c,title(atlas,a,label,131.));
    }
    return c;
}
}

fragment float4 SMOrbit(SCENE_INPUT) {
    SCENE_SETUP
    if(a.tag.x==0) {
        float3 bg=orrery::galaxy(P,f,surfaceMap);
        float3 c=orrery::planet(bg,P,f);
        float2 clock=P-float2(0,f.display.y*.447);
        c+=float3(.69,.78,.93)*clockInk(clock/1.39,f);
        return solid(c+.009*grain(vin.position.xy));
    }
    float r=a.detail.x,depth=a.detail.y;
    float2 q=p/r;
    float d=length(q);
    // Keep each moon recognisable when several agents finish together.
    // The limb and the badge carry state while the rock keeps its own colour.
    float3 tint=a.tint.rgb;
    float4 c=0.;
    ink(c,tint,.135*glow(p,1.22*r));
    if(d<1.1) {
        float3 n=float3(q,sqrt(saturate(1.-d*d)));
        float3 l=normalize(float3(-.895,-.39,-.075));
        float direct=pow(smoothstep(-.105,.991,dot(n,l)),.54);
        float3 col=orrery::terrain(n,a)*(.11+1.07*direct)+tint*(.066+.54*pow(1.-n.z,3.));
        col+=orrery::warm*.46*direct*pow(1.-n.z,2.);
        ink(c,col,coverage((d-1.)*r));
        ink(c,tint,fall(.76,(d-1.)*r)*.52);
        if(a.tag.z!=0) ink(c,signal(a),fall(.85,(d-1.075)*r));
    }
    int moons=min(4,int(a.tint.w));
    for(int i=0;i<moons;i++) {
        float angle=(i-.5*(moons-1))*.76+.38*sin(.87*a.motion.x);
        float2 moon=p-rot(float2(0,-r-16.),angle);
        ink(c,tint,.33*glow(moon,12.));
        disc(c,moon,6.8,tint*.46);
        disc(c,moon+float2(1.6,1.5),5.,mix(tint,float3(1.),.53));
    }
    over(c,orrery::signature(p-float2(0,r+7.),a,f,atlas));
    if(depth<0.) c*=smoothstep(f.style.z-.74,f.style.z+.74,length(P));
    return c;
}
