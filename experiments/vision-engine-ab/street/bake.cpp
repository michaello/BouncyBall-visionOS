// World-space surface light baker. No camera images or external scene assets.
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <fstream>
#include <iostream>
#include <thread>
#include <vector>
using namespace std;
using V=float __attribute__((ext_vector_type(3)));
using Pixel=unsigned char[3];
constexpr int N=4096;
Pixel scans[4][2048][2048];
unsigned char film[2048][N];
Pixel walls[N][N],ads[N][N],asphalt[2048][N];
V all(float s){return V{s,s,s};}
float dot(V a,V b){auto c=a*b;return c.x+c.y+c.z;}
V norm(V a){return a/sqrtf(max(1.e-15f,dot(a,a)));}
V cross(V a,V b){return a.yzx*b.zxy-a.zxy*b.yzx;}
V low(V a,V b){return __builtin_elementwise_min(a,b);}
V high(V a,V b){return __builtin_elementwise_max(a,b);}
float mx(V a){return max(a.x,max(a.y,a.z));}
float mn(V a){return min(a.x,min(a.y,a.z));}
float sat(float v){return clamp(v,0.f,1.f);}
float sq(float v){return v*v;}
float fract(float v){return v-floorf(v);}
float hsh(int a,int b){
    unsigned v=unsigned(a)*357239u+unsigned(b)*268582165u;
    v=(v^(v>>15))*0x7feb352du; v=(v^(v>>15))*0x846ca68bu;
    return float(v^(v>>16))*(1.f/4294967296.f)-.5f;
}
float noise(float a,float b){
    int i=floorf(a),j=floorf(b);
    float u=a-i,v=b-j;u=u*u*(3-2*u);v=v*v*(3-2*v);
    return (1-v)*((1-u)*hsh(i,j)+u*hsh(i+1,j))+v*((1-u)*hsh(i,j+1)+u*hsh(i+1,j+1));
}
float field(float a,float b){
    return noise(a,b)+.52f*noise(a*2.47f,b*2.45f)+.27f*noise(a*5.16f,b*5.23f)+.12f*noise(a*12.9f,b*11.76f);
}
istream& operator>>(istream& s,V& a){float x,y,z;s>>x>>y>>z;a={x,y,z};return s;}
struct Rect{int x,y,w,h;};
struct Quad{V p,u,v,normal,color;float glow;int mat;Rect r;};
struct Box{V p,lo,hi; int face;};
struct Light{V p,c;float power;};
struct Node{V lo,hi;int l,r,begin,end;};
struct Ray{V p,inv;};
vector<Quad> F;
vector<Box> B;
vector<Node>T;
vector<Light>L;
int bounds[8];
int build(int a,int b){
    int id=T.size();
    Node n{all(1e7),all(-1e7),-1,-1,a,b};
    for(int i=a;i<b;i++){n.lo=low(n.lo,B[i].lo);n.hi=high(n.hi,B[i].hi);}
    T.push_back(n);
    if(b-a>5){
        V spread=n.hi-n.lo;
        int axis=spread.x>max(spread.y,spread.z)?0:spread.y>spread.z?1:2;
        int mid=(a+b)/2;
        nth_element(B.begin()+a,B.begin()+mid,B.begin()+b,[axis](auto& l,auto& r){return l.p[axis]<r.p[axis];});
        T[id].l=build(a,mid);T[id].r=build(mid,b);
    }
    return id;
}
inline float slab(V lower,V upper,const Ray& ray){
    auto a=(lower-ray.p)*ray.inv,b=(upper-ray.p)*ray.inv;
    float t=mx(low(a,b));
    return mn(high(a,b))>=max(0.f,t)?t:1.e9f;
}
template<bool shadow>
bool cast(int index,const Ray& r,float& d,int& hit){
    auto& n=T[index];
    if(slab(n.lo,n.hi,r)>=d)return false;
    if(n.l>=0){
        if(cast<shadow>(n.l,r,d,hit)&&shadow)return true;
        return cast<shadow>(n.r,r,d,hit);
    }
    for(int i=n.begin;i<n.end;i++){
        float t=slab(B[i].lo,B[i].hi,r);
        if(t>1.e-4f && t<d){
            hit=i;d=t;
            if(shadow)return true;
        }
    }
    return false;
}
void set(Pixel& out,V c){
    for(int k=0;k<3;k++)out[k]=static_cast<unsigned char>(255*sat(c[k])+.5f);
}
V read(Pixel& in){return V{float(in[0]),float(in[1]),float(in[2])}/255.f;}
V texel(int layer,float u,float v){
    return read(scans[layer][int(fract(v)*2048)&2047][int(fract(u)*2048)&2047]);
}
V tonemap(V c){
    c=high(c,all(0.f));
    return __builtin_elementwise_sqrt(c/(c+all(.74f)));
}
V shade(const Quad& f,V p,float v,const vector<int>& nearest,int sx,int sy){
    V n=f.normal;
    float x=p.x+p.z,y=abs(n.y)>.8f?p.x-p.z:p.y;
    float coarse=field(1.22f*x,y*.73f),mottle=field(x*9.1f,y*8.55f);
    float streak=field(x*13.52f,y*.631f);
    float stain=sat((streak+coarse-0.2f)*1.67f);
    float grain=hsh(sx,sy);
    float wear=.94f+.19f*coarse+.19f*mottle+.135f*grain;
    V albedo=f.color;
    if(f.mat==0||f.mat==4){
        // Match the scale of the scanned plaster and keep its grain continuous at corners.
        V lime=texel(3,(p.x+p.z)/1.85f,(p.y+(n.y>.8f?p.z:0.f))/1.85f);
        float fleck=dot(lime,V{.25f,.59f,.16f});
        albedo*=low(lime*1.46f,all(1.46f));
        wear*=(.42f+.9f*fleck)*(1.f-.58f*stain);
        wear*=.72f+.28f*sat(p.y*2.f+coarse);
        if(f.mat==4){
            float t=abs(n.y)>.8f?2.5f:6.5f;
            float joint=min(fract(t*p.x+t*p.z),fract(t*y));
            wear*=.48f+.52f*sat((joint+grain*.05f)*18.f);
        }
    }
    if(f.mat==2)wear+=.28f*field(3*x,72*y);
    if(f.mat==1){
        wear*=.96f-.32f*stain;
        albedo+=V{.072f,.015f,.002f}*sat(4*(mottle+streak-.55f));
    }
    if(f.mat==3 && f.glow>.08f){
        float blind=1-.55f*sat((v-.14f)*28)*sat(.5f+3*noise(5*x,1));
        wear*=blind*(.73f+.32f*v+.18f*noise(x*7,y));
    }
    V sky{.009f,.034f,.047f};
    V indirect=sky*(.77f+.4f*n.y+min(.65f,p.y*.045f));
    if(p.y<4.2f && abs(p.z)>3.f)indirect*=.66f;
    V illuminance=indirect,shine{};
    V eye=norm(V{-2.7f,1.59f,0}-p);
    float occ=1;
    if(f.glow<.1f && abs(p.x)<19 && p.y<13){
        // Three diffuse occlusion rays, varying their azimuth over each island.
        for(int j=0;j<3;j++){
            V r=norm(V{hsh(sx+101*j,sy),hsh(sy+32*j,sx-83),hsh(sx,sy+j*51)});
            V dir=norm(n+r*.94f);
            float d=.72f;int hit=-1;
            if(cast<true>(0,{p+n*.005f,1.f/(dir+all(1.e-7f))},d,hit))
                occ-=.245f*(1-d/.82f);
        }
    }
    for(int li:nearest){
        auto& l=L[li];V to=l.p-p;
        float dist=dot(to,to);
        if(dist>63.f)continue;
        to/=sqrtf(max(dist,.00001f));
        float ndl=dot(n,to);
        if(ndl<=0)continue;
        float strength=l.power/(.31f+dist*1.22f);
        if(strength<.034f)continue;
        float d=sqrtf(dist)-.14f;int hit=-1;
        if(strength>.24f && f.glow<.04f && cast<true>(0,{p+n*.005f,1.f/(to+all(.000001f))},d,hit))strength*=.16f;
        V energy=l.c*strength;
        illuminance+=energy*ndl;
        float halfway=sat(dot(n,norm(to+eye)));
        float spec=sq(sq(sq(halfway)));
        shine+=energy*spec*spec*spec;
    }
    float polished=f.mat==3?.38f:f.mat==1?.21f:.009f;
    const bool cab=p.x>6.4f && p.x<11.5f && p.z<-1.f && p.z>-3.f && p.y<2.f;
    if(cab || f.mat==3){
        // Fresnel sky edge on plate glass, bright, narrow bands on curved clearcoat.
        V ray=2.f*dot(eye,n)*n-eye;
        float strip=expf(-28*sq(ray.y-.36f-.2f*ray.x));
        float fresnel=.035f+.965f*sq(sq(1-sat(dot(eye,n))));
        V tint=ray.z<0 ? V{1.f,.17f,.035f} : V{.028f,.71f,.67f};
        shine+=tint*((strip*.63f+.15f)*(.15f+fresnel));
        if(cab && f.mat==5)polished=.38f;
    }
    V lin=albedo*((illuminance*occ*occ)+f.glow)*wear+shine*polished*occ*(1+.68f*mottle);
    if(f.mat==1)lin+=V{.005f,.009f,.013f}*sat(.5f+dot(n,eye))*.63f;
    // Deep wet blacks with colored light in the mids. No uniform ambient wash.
    V col=tonemap(lin*.7f);
    if(f.glow<.08f){
        float grey=dot(col,V{.25f,.63f,.12f});
        col=high(col*1.26f-all(.26f*grey+.045f),all(.003f));
        col=col*(.72f+.34f*sat(grey*2));
    }
    if(f.glow>.07f && f.mat==3)col=tonemap(lin*2.9f);
    // Deepen recesses and let the light pools fall off under shop eaves.
    if(f.glow<.1f){
        float awning=sat((abs(p.z)-2.7f)*2)*sat(3.45f-p.y);
        col*=1.f-awning*(.14f+.21f*sq(sinf(p.x*1.36f)));
        col*=.75f+.25f*sat((p.y-.11f)*3);
        col*=V{.94f,.96f,1.05f};
        if(p.x>6.6f && p.x<11.4f && p.z<-.95f && p.z>-3.f && p.y<1.75f && f.mat==3){
            col=col*.42f+V{.05f,.24f,.31f}*sat(.27f+streak*.6f+sin(p.z*7.f)*.29f);
        }
    }
    float distance=sqrtf(dot(p,p));
    float mist=1.f-expf(-max(0.f,distance-5.f)*.031f);
    V vapor{.045f,.192f,.207f};
    vapor+=V{.44f,.14f,.025f}*expf(-.09f*sq(p.z+3.5f)-.25f*sq(p.y-2.8f))*sat((p.x-10)*.26f);
    mist=sat(mist*1.25f);
    if(!cab && p.y<3.8f && abs(p.z)>2.9f && f.glow<.1f){
        float lantern=expf(-.48f*sq(p.x-3.55f)-.61f*sq(p.y-1.78f))*sat(-p.z-2.9f);
        // The mint fluorescent inside the open workshop and its desk lamp
        // throw diffuse light onto the walls even behind the roller housing.
        float workshop=expf(-.23f*sq(p.x-4.f)-.45f*sq(p.y-1.53f))*sat((p.z-2.9f)*1.5f);
        float bench=expf(-.84f*sq(p.x-5.f)-.65f*sq(p.z-5.7f)-.67f*sq(p.y-1.48f));
        float tube=expf(-.37f*sq(p.x-3.25f)-.54f*sq(p.z-4.58f));
        V bounce=V{.018f,.063f,.061f}*workshop+V{.29f,.153f,.052f}*bench+V{.009f,.049f,.044f}*tube;
        col=col*(.78f+.26f*lantern+.63f*workshop)+V{.29f,.093f,.012f}*lantern;
        col+=bounce*(.57f+.43f*occ)*(.6f+.8f*mx(f.color))*(.89f+.30f*wear);
    }
    col=col*(1-mist)+vapor*mist;
    if(p.y>3)col+=V{.025f,.068f,.09f}*sat((p.y-3)*.36f);
    return col;
}
void paint(int id){
    auto& f=F[id];auto r=f.r;
    vector<int>nearby;
    if(f.glow<1.f){
        float extent=6+sqrtf(dot(f.u,f.u)+dot(f.v,f.v))*.5f;
        for(int j=0;j<int(L.size());j++){V d=L[j].p-f.p;if(dot(d,d)<extent*extent)nearby.push_back(j);}
    }
    for(int j=0;j<r.h;j++)for(int i=0;i<r.w;i++){
        float u=(i+.5f)/r.w,v=(j+.5f)/r.h;
        V p=f.p+(u-.5f)*f.u+(v-.5f)*f.v;
        set(walls[r.y+j][r.x+i],shade(f,p,v,nearby,r.x+i,r.y+j));
    }
    for(int j=-2;j<r.h+2;j++)for(int i=-2;i<r.w+2;i++){
        if(j>=0&&i>=0&&i<r.w&&j<r.h)continue;
        auto& a=walls[r.y+clamp(j,0,r.h-1)][r.x+clamp(i,0,r.w-1)];
        copy(a,a+3,walls[r.y+j][r.x+i]);
    }
}
V mirror(V p,V dir){
    float d=94;int hit=-1;
    cast<false>(0,{p,1.f/dir},d,hit);
    if(hit<0)return V{.13f,.25f,.33f};
    auto& b=B[hit];
    V delta=p+dir*d-b.p;
    V q=__builtin_elementwise_abs(delta/(b.hi-b.lo));
    int a=q.x>=max(q.y,q.z)?0:q.y>=q.z?1:2;
    auto& f=F[b.face<0?-1-b.face:b.face+2*a+(delta[a]>0)];
    int x=f.r.x+int(sat(.5f+dot(delta,f.u)/dot(f.u,f.u))*(f.r.w-1));
    int y=f.r.y+int(sat(.5f+dot(delta,f.v)/dot(f.v,f.v))*(f.r.h-1));
    if(b.face<0)return read(ads[y][x])*1.26f;
    return read(walls[y][x])*(1.f+min(1.f,f.glow*.22f));
}
V road(int i,int j){
    float edges[]={-25,-9,-5.5,-2.5,2.5,5.5,9,25};
    int seg=0;
    while(bounds[seg+1]<=i)seg++;
    float x=edges[seg]+(edges[seg+1]-edges[seg])*(i+.5f-bounds[seg])/(bounds[seg+1]-bounds[seg]);
    float z=(j+.5f)*9/2048-4.5f;
    float fine=hsh(i,j),a=field(x*1.4f,z*1.47f),b=field(x*15,z*9);
    // Three-metre scan. Distort the repeats gently while following the flow of water.
    float u=x/3.f+.06f*noise(x*.51f,z*.62f),v=z/3.f+.09f*noise(z*.6f,x*.74f);
    V base=texel(0,u,v),normal=texel(1,u,v)*2.f-all(1);
    float grit=texel(2,u,v).x;
    float patch=sat(.42f+a*2.41f+b*.52f+fine*.16f);
    float oil=field(x*3.6f,z*2.9f)+.38f*b+.15f*fine;
    float gloss=sat(.69f+oil*2.5f+(.56f-grit)*.98f);
    float rough=(.025f+.109f*(1-gloss));
    float jitter=.031f*noise(x*227,z*14)+.012f*field(47*x,32*z)+normal.x*.064f*(1.1f-gloss);
    V p{x,.022f,z};
    V view=norm(p-V{-2.7f,-1.59f,0});
    V ref{};
    // Integrate the microfacet lobe of a rain-wet surface. A low frequency
    // reflection field is baked in world coordinates, not a projected backdrop.
    for(int k=0;k<3;k++){
        V delta=V{hsh(i+137*k,j),hsh(i-777,j+k*74),hsh(i+k*89,j+43)}*rough;
        V dir=view+delta+V{0,jitter*2.3f,jitter};
        dir.y=max(.022f,dir.y);
        ref+=mirror(p,dir)/3.f;
    }
    float fleck=.44f*field(76*x,89*z)+.4f*fine+(base.x-.39f)*1.86f+normal.y*.76f;
    float wet=.34f+.38f*gloss+.17f*patch;
    V c=base*V{.153f,.243f,.267f}*(.94f+.28f*b+.35f*fleck+.18f*a);
    c+=ref*ref*.78f*wet*(.83f+.66f*sat(1-view.y))*(.84f+fleck*.33f);
    for(auto& l:L){
        if(abs(l.p.x-x)>6)continue;
        float dist=sq((l.p.x-x)*.52f)+sq(l.p.z-z);
        c+=l.c*(.0063f*l.power/(1.27f+dist))*(.83f+.27f*fleck);
    }
    // Uneven, longitudinal neon streaks along the two gutters.
    float streak=field(x*9,z*57)*.51f+field(x*1.3f,z*17)*.38f;
    float off=abs(z)-1.82f+streak*.45f+.15f*sin(1.5f*x);
    float alpha=expf(-off*off*3.f)*sat(.32f+streak+fleck*.24f+gloss*.5f);
    V side=z>0? V{.008f,.47f,.42f}:V{.85f,.103f,.024f};
    c+=side*alpha*(.50f+.33f*cos(x*1.65f+z*1.1f));
    // Incidence changes across the aggregate. Cool light on the wet side of
    // each stone and grazing neon in the gutter retain dark, dry gaps.
    float rake=sat(.22f+normal.x*1.29f-normal.y*.69f+.52f*fleck-.28f*grit);
    c+=V{.22f,.28f,.31f}*rake*(.52f+.48f*gloss);
    float wash=expf(-2.42f*sq(z-2.18f+streak*.63f)-.071f*sq(x-1.83f));
    c+=V{.035f,.54f,.48f}*wash*sat(.06f+streak+.44f*gloss+.35f*fleck);
    float amber=expf(-2.3f*sq(z+2.22f+streak*.56f)-.098f*sq(x-2.5f));
    c+=V{.58f,.241f,.038f}*amber*sat(.42f+gloss*.4f+fleck+streak);
    // Short slicks at the edges of the rally lane reveal reflected 3D signs in stereo.
    float wetness=sat((oil+.18f+a*.55f)*2.9f)*sat((3.1f-abs(z))*4)*sat((12.f-abs(x))*.5f);
    wetness*=sat((abs(z)-.3f)*2.f+sat(abs(x)-1.4f));
    float wave=sin(x*417+field(x*50,z*17)*7)*.14f;
    film[j][i]=static_cast<unsigned char>(255*sat(1-wetness*sat(.28f+wave+fleck*.41f+gloss*.16f)));
    c*=.91f;
    // Fine cracks, bitumen patches, worn double yellow lines.
    float seam=abs(noise(.68f*x,.85f*z)+.074f*b+.022f*fleck);
    c*=.6f+.4f*sat(seam*112.f);
    float line=abs(abs(abs(z)-2.91f)-.098f);
    float stripe=sat((.046f-line+fine*.012f)*450)*sat(.96f+1.8f*b+.72f*fleck);
    if(abs(x)>18)stripe=0;
    c=c*(1-.58f*stripe)+V{.76f,.51f,.12f}*stripe*(.74f+.24f*fleck);
    // Table occlusion and contact footprints.
    // Soft undercarriage occlusion, tire contact, and tail lamp spill.
    float footprint=sat((2.57f-abs(x-9))/.48f)*sat((1.11f-abs(z+2))/.35f);
    c*=1-.95f*footprint;
    for(float wheel:{7.62f,10.38f})for(float lane:{-1.25f,-2.75f})
        c*=1-.77f*expf(-15*(sq(x-wheel)+sq(z-lane)));
    for(float lane:{-1.43f,-2.58f}){
        float q=lane+.15f*streak+.07f*fleck;
        c+=V{.82f,.012f,.026f}*expf(-.83f*sq(x-6.39f)-13*sq(z-q))*sat(.62f+streak+fleck*.23f);
    }
    c*=1-.7f*sat((abs(z)-2.96f)/.19f);
    for(V cone:{V{12.8f,0,2.41f},V{14.11f,0,2.59f},V{16.42f,0,2.64f}})
        c*=1-.86f*expf(-10*(sq(x-cone.x)+sq(z-cone.z)));
    float shade=sat((1.7f-abs(x))/.67f)*sat((1.04f-abs(z))/.5f);
    c*=1-.78f*shade;
    for(float xx:{-1.12f,-.26f,.26f,1.12f})for(float zz:{-.589f,.589f})
        c*=1-.8f*expf(-80*(sq(x-xx)+sq(z-zz)));
    float haze=sat((abs(x)-6)*.025f);
    return c*(1-haze)+V{.047f,.165f,.18f}*haze;
}
template<class Function>void parallel(int count,Function fn){
    atomic<int> next{0};vector<thread> threads;
    for(int j=0;j<10;j++)threads.emplace_back([&]{for(int i;(i=next++)<count;)fn(i);});
    for(auto& t:threads)t.join();
}
int main(){
    ifstream in("blocks");
    int nq,nb,np,nl;in>>nq>>nb>>np>>nl;
    for(auto& x:bounds)in>>x;
    F.resize(nq+np);B.resize(nb+np);L.resize(nl);
    for(int i=0;i<nq;i++){
        auto& f=F[i];in>>f.p>>f.u>>f.v>>f.color>>f.glow>>f.mat>>f.r.x>>f.r.y>>f.r.w>>f.r.h;
        f.color/=255;f.color*=f.color;f.normal=norm(cross(f.v,f.u));
    }
    for(int i=0;i<nb;i++){
        auto& b=B[i];V s;in>>b.p>>s>>b.face;
        b.lo=b.p-s*.5f;b.hi=b.p+s*.5f;
    }
    for(int i=0;i<np;i++){
        auto& f=F[nq+i];in>>f.p>>f.u>>f.v>>f.r.x>>f.r.y>>f.r.w>>f.r.h;
        auto& b=B[i+nb];b.p=f.p;b.face=-1-(nq+i);
        V ext=__builtin_elementwise_abs(f.u+f.v)*.5f+all(.001f);
        b.lo=b.p-ext;b.hi=b.p+ext;
    }
    for(auto& l:L){in>>l.p>>l.c>>l.power;l.c/=255;l.c*=l.c;}
    if(!in || !ifstream("panels.rgb",ios::binary).read((char*)ads,sizeof ads))return 2;
    if(!ifstream("scans.rgb",ios::binary).read((char*)scans,sizeof scans))return 3;
    build(0,int(B.size()));
    parallel(nq,paint);
    cerr<<"baked "<<nq<<" surfaces"<<endl;
    ofstream("bake0.rgb",ios::binary).write((char*)walls,sizeof walls);
    parallel(2048,[](int y){for(int x=0;x<N;x++)set(asphalt[y][x],road(x,y));});
    ofstream("bake2.rgb",ios::binary).write((char*)asphalt,sizeof asphalt);
    ofstream("film.mask",ios::binary).write((char*)film,sizeof film);
    cerr<<"baked asphalt"<<endl;
}
