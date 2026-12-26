// Independent asset reference. World coordinates in meters. CPU-only ray casting.
#include <algorithm>
#include <array>
#include <atomic>
#include <cmath>
#include <cstdlib>
#include <fstream>
#include <iostream>
#include <thread>
#include <vector>

using namespace std;
using V = float __attribute__((ext_vector_type(3)));
V vec(float f) {return {f,f,f};}
float dot(V a,V b) { auto v=a*b; return v.x+v.y+v.z; }
V unit(V a) {return a/sqrtf(dot(a,a));}
V cross(V a,V b) {return a.yzx*b.zxy-a.zxy*b.yzx;}
float highest(V a) {return max(a.x,max(a.y,a.z));}
float lowest(V a) {return min(a.x,min(a.y,a.z));}
istream& operator>>(istream& is,V& v) {
    float x,y,z; is>>x>>y>>z; v=V{x,y,z};return is;
}
struct Lamp {V pos,color;float power;};
struct Box {V pos,lo,hi,color;float glow,rough;int type;};
struct Node {V lo,hi;int start,end,left,right;};
vector<Lamp> lights;
vector<Box> objects;
vector<Node> tree;
unsigned char tex[512][1024][3];
int build(int start,int end) {
    int me=tree.size();
    Node n{vec(1e6),vec(-1e6),start,end,-1,-1};
    for(int i=start;i<end;i++){
        n.lo=__builtin_elementwise_min(n.lo,objects[i].lo);
        n.hi=__builtin_elementwise_max(n.hi,objects[i].hi);
    }
    tree.push_back(n);
    if(end-start>4) {
        V extent=n.hi-n.lo;
        int axis=highest(extent)==extent.x?0:(extent.y>extent.z?1:2);
        int mid=(start+end)/2;
        nth_element(objects.begin()+start,objects.begin()+mid,objects.begin()+end,[&](const Box&a,const Box&b){return a.pos[axis]<b.pos[axis];});
        tree[me].left=build(start,mid);
        tree[me].right=build(mid,end);
    }
    return me;
}
struct Ray {V origin,inverse;};
inline float test(V lo,V hi,Ray r,float upper) {
    V a=(lo-r.origin)*r.inverse,b=(hi-r.origin)*r.inverse;
    float t=highest(__builtin_elementwise_min(a,b));
    if(t>=upper || lowest(__builtin_elementwise_max(a,b))<max(0.f,t))return 1e9;
    return t;
}
void cast(int idx,Ray r,float& best,int& hit) {
    auto& n=tree[idx];
    if(test(n.lo,n.hi,r,best)>best)return;
    if(n.left>=0) {
        cast(n.left,r,best,hit);cast(n.right,r,best,hit);
    }else{
        for(int i=n.start;i<n.end;i++){
            float t=test(objects[i].lo,objects[i].hi,r,best);
            if(t>1e-4f && t<best){best=t;hit=i;}
        }
    }
}
float fract(float x){return x-floorf(x);}
float noise(float x,float y) {
    return fract(sinf(floorf(x)*11.76f+floorf(y)*93.56f)*45182.187f)-.5f;
}
float fbm(float x,float y){
    float s=0;
    for(int i=0;i<4;i++){
        float u=fract(x),v=fract(y);
        s+=((1-u)*((1-v)*noise(x,y)+v*noise(x,y+1))+u*((1-v)*noise(x+1,y)+v*noise(x+1,y+1)))/(i+1);
        x*=2.24f;y*=2.2f;
    }
    return s;
}
V trace(V eye,V dir,bool primary) {
    int hit=-1;
    float dist=80.f;
    cast(0,{eye,1.f/dir},dist,hit);
    V mist{.009f,.015f,.042f};
    if(hit<0)return mist*(1.4f+max(0.f,dir.y)*.8f);
    auto& o=objects[hit];
    V p=eye+dir*dist;
    V d=__builtin_elementwise_abs(p-o.pos)/(o.hi-o.lo);
    int axis=highest(d)==d.x?0:highest(d)==d.y?1:2;
    V normal=vec(0);
    normal[axis]=copysignf(1,p[axis]-o.pos[axis]);
    float haze=expf(-dist*.024f);
    V material=o.color*o.color;
    float x=p.x,z=p.z;
    float wet=0;
    if(o.type==1){
        const auto& px=tex[int((z+4.5f)*512/9)&511][int((x+10)*1024/20)&1023];
        material=V{float(px[0]),float(px[1]),float(px[2])}/255.f;
        material*=material;
        wet=clamp(.42f+2.1f*fbm(x*1.12f,z*2.86f),0.f,1.f);
    }else if(!o.glow){
        material*=.91f+.29f*fbm((x+z)*5,p.y*1.3f)+.07f*noise((x+z)*120,p.y*150);
    }
    V base=V{.052f,.11f,.25f}*(.82f+.38f*normal.y),spec=vec(0);
    if(o.glow<1.f){
        for(auto &l:lights){
            V to=l.pos-p;
            float d2=dot(to,to);
            if(d2>115.f)continue;
            to/=sqrtf(d2);
            float diffuse=dot(to,normal);
            if(diffuse<=0)continue;
            V irr=l.color*l.color*(l.power*.011f/(1.7f+d2));
            base+=irr*diffuse;
            V half=unit(to-dir);
            float h=max(dot(half,normal),0.f);
            spec+=irr*powf(h,18+100*(1-o.rough))*(.15f+.67f*wet);
        }
    }
    V lit=material*(base+o.glow)+spec;
    if(primary && o.type==1){
        float a=.048f-.039f*wet;
        V bump{a*fbm(x*42,z*54),1,a*fbm(z*56,x*37)};
        bump=unit(bump);
        V ray=unit(dir-2*dot(dir,bump)*bump);
        if(ray.y>0)lit+=trace(p+normal*.001f,ray,false)*(.062f+.48f*wet)*(.8f-.55f*abs(dir.y));
    }
    return lit*haze+mist*(1.f-haze);
}
int main(int argc,char** argv) {
    if(argc!=4)return 1;
    ifstream input(argv[1]);
    ifstream(argv[2],ios::binary).read(reinterpret_cast<char*>(tex),sizeof tex);
    int n,l;
    input>>n>>l;
    while(n--){
        V center,size,c;float g,r;int type;
        input>>center>>size>>c>>g>>r>>type;
        objects.push_back({center,center-size*.5f,center+size*.5f,c,g,r,type});
    }
    while(l--){
        Lamp a;
        input>>a.pos>>a.color>>a.power;
        lights.push_back(a);
    }
    V eye,target;float fov;
    if(!(input>>eye>>target>>fov))return 2;
    build(0,objects.size());
    V forward=unit(target-eye);
    V right=unit(cross(forward,V{0,1,0}));
    V up=cross(right,forward);
    constexpr int W=1920,H=1080;
    float zoom=2*tanf(fov*3.14159265f/360)/H;
    vector<unsigned char> picture(W*H*3);
    atomic_int scan=0;
    auto draw=[&](){
        for(int y;(y=scan++)<H;){
            for(int x=0;x<W;x++){
                V linear=vec(0);
                for(int j=0;j<2;j++){
                    V dir=unit(forward+zoom*((x+.25f+.5f*j-W/2)*right-(y+.25f+.5f*j-H/2)*up));
                    linear+=trace(eye,dir,true)*.5f;
                }
                for(int k=0;k<3;k++){
                    float c=linear[k]*1.12f;
                    c=(c*(2.51f*c+.03f))/(c*(2.43f*c+.59f)+.14f);
                    picture[3*(y*W+x)+k]=int(255*sqrtf(clamp(c,0.f,1.f)));
                }
            }
        }
    };
    thread a(draw),b(draw),c(draw);
    draw();a.join();b.join();c.join();
    ofstream out(argv[3],ios::binary);
    out.write(reinterpret_cast<char*>(picture.data()),picture.size());
    return out?0:3;
}
