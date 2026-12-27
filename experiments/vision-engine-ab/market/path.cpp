// Bake irradiance at street level. Positions use the game's metres, Y up.
// Sample rectangular sources explicitly, reflect diffuse paths with a cosine PDF.
#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <stdexcept>
#include <thread>
#include <vector>
using namespace std;
constexpr float pi=3.14159265f;
struct V {
    float x=0,y=0,z=0;
    V operator+(V b) const{return {x+b.x,y+b.y,z+b.z};}
    V operator-(V b) const{return {x-b.x,y-b.y,z-b.z};}
    V operator*(V b) const{return {x*b.x,y*b.y,z*b.z};}
    V operator*(float b) const{return {x*b,y*b,z*b};}
    float at(int i)const{return i==0?x:i==1?y:z;}
};
V low(V a,V b){return {min(a.x,b.x),min(a.y,b.y),min(a.z,b.z)};}
V high(V a,V b){return {max(a.x,b.x),max(a.y,b.y),max(a.z,b.z)};}
float dot(V a,V b){return a.x*b.x+a.y*b.y+a.z*b.z;}
V cross(V a,V b){return {a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x};}
V unit(V a){return a*(1/sqrtf(dot(a,a)));}
struct Random {
    uint32_t s;
    float operator()(){
        s^=s<<13;s^=s>>17;s^=s<<5;
        return (s>>8)*0x1p-24f;
    }
    V cosine(V n){
        float a=2*pi*(*this)(),q=(*this)();
        auto u=unit(cross(n,abs(n.y)<.9f?V{0,1,0}:V{0,0,1}));
        return u*(cosf(a)*sqrtf(q))+cross(n,u)*(sinf(a)*sqrtf(q))+n*sqrtf(1-q);
    }
};
struct Triangle {V a,e,f,normal,color,mid;};
struct Bounds {
    V lo={1e6,1e6,1e6},hi={-1e6,-1e6,-1e6};
    int start=0,end=0,left=-1,right=-1;
    void add(V p){lo=low(lo,p);hi=high(hi,p);}
};
vector<Triangle> faces;
vector<Bounds> nodes;
void triangle(V a,V b,V c,V col){
    V n=cross(b-a,c-a);
    if(dot(n,n)>1e-18f)faces.push_back({a,b-a,c-a,unit(n),col,(a+b+c)*(1.f/3)});
}
void panel(V p,V width,V height,V color){
    triangle(p,p+width,p+height,color);
    triangle(p+width,p+height,p+width+height,color);
}
template<typename T>T readValue(ifstream &in){
    T t;in.read(reinterpret_cast<char*>(&t),sizeof t);
    if(!in)throw runtime_error("truncated table");
    return t;
}
void loadTable(){
    ifstream in("FoldingTable.bin",ios::binary);
    int sections=readValue<int>(in);
    if(sections<1||sections>256)throw runtime_error("bad section count");
    for(int i=0;i<sections;i++){
        int count=readValue<int>(in),indices=readValue<int>(in);
        V color=readValue<V>(in);
        if(count<1||count>1000000||indices<3||indices%3||indices>6000000)throw runtime_error("bad geometry");
        vector<V> points(count);
        for(V &p:points){
            V v=readValue<V>(in);
            p=V{v.x,v.z,v.y}*.01f;
        }
        for(int j=0;j<indices;j+=3){
            auto a=readValue<int>(in),b=readValue<int>(in),c=readValue<int>(in);
            triangle(points.at(a),points.at(b),points.at(c),color);
        }
    }
}
int build(int start,int end){
    Bounds box,centres;
    box.start=start;box.end=end;
    for(int i=start;i<end;i++){
        auto &f=faces[i];
        box.add(f.a);box.add(f.a+f.e);box.add(f.a+f.f);centres.add(f.mid);
    }
    int id=int(nodes.size());nodes.push_back({});
    if(end-start>6){
        auto d=centres.hi-centres.lo;
        int axis=d.x>d.y&&d.x>d.z?0:(d.y>d.z?1:2),mid=(start+end)/2;
        nth_element(faces.begin()+start,faces.begin()+mid,faces.begin()+end,
                    [axis](auto &a,auto &b){return a.mid.at(axis)<b.mid.at(axis);});
        box.left=build(start,mid);box.right=build(mid,end);
    }
    nodes[id]=box;return id;
}
struct Ray{
    V p,d,inv;
    Ray(V p,V d):p(p),d(d),inv{1/d.x,1/d.y,1/d.z}{}
};
struct Hit{float depth=1e6;int index=-1;};
template<bool shadow>bool trace(const Ray &ray,int node,Hit &h){
    auto &box=nodes[node];
    auto a=(box.lo-ray.p)*ray.inv,b=(box.hi-ray.p)*ray.inv;
    V l=low(a,b),r=high(a,b);
    if(max(max(l.x,l.y),max(0.f,l.z))>min(min(r.x,r.y),min(r.z,h.depth)))return false;
    if(box.left>=0){
        if(trace<shadow>(ray,box.left,h)&&shadow)return true;
        return trace<shadow>(ray,box.right,h);
    }
    for(int i=box.start;i<box.end;i++){
        auto &f=faces[i];
        V t=ray.p-f.a,q=cross(ray.d,f.f);
        float det=dot(f.e,q);
        if(abs(det)<1e-11f)continue;
        float u=dot(t,q)/det;
        if(u<0||u>1)continue;
        V s=cross(t,f.e);
        float v=dot(ray.d,s)/det;
        if(v<0||u+v>1)continue;
        float dist=dot(f.f,s)/det;
        if(dist<=.00008f||dist>=h.depth)continue;
        h={dist,i};
        if(shadow)return true;
    }
    return h.index>=0;
}
struct Source {V center,u,v,power;};
vector<Source> lamps;
void market(){
    panel({-12,0,-4},{24,0,0},{0,0,8},{.12,.115,.105});
    for(float side:{-1.f,1.f}){
        const bool red=side<0;
        float setback=red?0.f:.85f;
        // Market stalls and canvas awnings are diffuse proxy surfaces. The splat
        // capture itself has no mesh or relightable material.
        V canvas=red?V{.58,.088,.046}:V{.085,.34,.44};
        panel({-11,.0f,3.55f*side+setback},{22,0,0},{0,3.9f,0},canvas);
        panel({-11,2.56f,2.26f*side+setback},{22,0,0},{0,.48f,1.54f*side},canvas);
        panel({-11,.01f,3.16f*side+setback},{22,0,0},{0,.92f,0},{.22,.18,.15});
        panel({-11,.93f,3.16f*side+setback},{22,0,0},{0,0,.38f*side},{.46,.35,.25});
        for(int j=-2;j<=2;j++){
            float x=j*3.4f+(red?.36f:-.48f);
            const V warm={1,.78,.59},tint=red?V{1,.15,.078}:V{.36,.75,1};
            lamps.push_back({{x,2.25f,2.69f*side+setback*clamp((4-x)/4.8f,0.f,1.f)},{1.45f,0,0},{0,.14f,side*.38f},
                             (j%2==0?tint:warm)*9.4f});
        }
    }
    for(float x:{-4.7f,.9f,5.9f})
        lamps.push_back({{x,4.15f,.16f},{1.8f,0,0},{0,0,1.35f},{15,14,12}});
}
V sampleLight(int i, V p,V n,Random &rng){
    auto l=lamps[i];
    V delta=l.center+l.u*(rng()-.5f)+l.v*(rng()-.5f)-p;
    float d2=dot(delta,delta);
    V area=cross(l.u,l.v);
    float f=max(0.f,dot(n,delta))*abs(dot(area,delta))/(pi*d2*d2);
    if(f==0)return {};
    Hit h{.99998f,-1};
    if(trace<true>({p,delta},0,h))return {};
    return l.power*f;
}
V direct(V p,Random &r){
    V c;
    for(int i=0;i<int(lamps.size());i++) c=c+sampleLight(i,p,{0,1,0},r);
    return c;
}
struct Indirect {V dome,first,second;};
Indirect indirect(V p,Random &r){
    V n={0,1,0},weight={1,1,1};
    Indirect out{};
    for(int depth=0;depth<=2;depth++){
        auto d=r.cosine(n);
        Hit h;
        trace<false>({p,d},0,h);
        V &bucket=depth==0?out.dome:depth==1?out.first:out.second;
        if(h.index<0){
            bucket=bucket+weight*V{.10,.13,.18};
            break;
        }
        if(depth==2)break;
        auto &f=faces[h.index];
        n=dot(d,f.normal)<0?f.normal:f.normal*(-1);
        p=p+d*h.depth+n*.00025f;
        weight=weight*f.color;
        auto &next=depth==0?out.first:out.second;
        next=next+weight*sampleLight(int(r()*lamps.size()),p,n,r)*float(lamps.size());
    }
    return out;
}
template<typename F>void rows(int height,F fn){
    atomic<int> next{0};
    auto run=[&](){
        for(;;){
            int j=next.fetch_add(1);
            if(j>=height)return;
            fn(j);
        }
    };
    thread helper(run);
    run();helper.join();
}
V samplePoint(float x, float y,int w){
    return {12*x/w-6,.00025f,12*y/w-3};
}
float srgb(float value){
    value=max(.0f,value);
    // Soft shoulder preserves the light pools on the wet asphalt.
    float t=value/(.40f+value);
    return t<=.0031308f?12.92f*t:1.055f*powf(t,1.f/2.4f)-.055f;
}
void pixel(ofstream &target,V v){
    for(float c:{v.x,v.y,v.z}){
        if(!isfinite(c))throw runtime_error("invalid path radiance");
        target.put(static_cast<char>(roundf(255*srgb(c))));
    }
}
float energy(V v){return dot(v,{.2126f,.7152f,.0722f});}
int main(){
    auto t0=chrono::steady_clock::now();
    loadTable();
    int table=int(faces.size());
    market();build(0,int(faces.size()));
    constexpr int W=1024,H=W/2,N=W/4,paths=80,perLamp=3;
    vector<Indirect> bounce(N*N/2);
    rows(N/2,[&](int j){
        for(int i=0;i<N;i++){
            int k=j*N+i;
            Random r{uint32_t(k+1)*2654435761u};
            Indirect &sum=bounce[k];
            for(int s=0;s<paths;s++){
                auto p=samplePoint(i+r(),j+r(),N);
                auto c=indirect(p,r);
                sum.dome=sum.dome+c.dome*(1.f/paths);
                sum.first=sum.first+c.first*(1.f/paths);
                sum.second=sum.second+c.second*(1.f/paths);
            }
        }
    });
    vector<V> base(W*H);
    rows(H,[&](int j){
        for(int i=0;i<W;i++){
            int k=j*W+i;
            Random r{uint32_t(k+1)*2246822519u};
            for(int s=0;s<perLamp;s++)
                base[k]=base[k]+direct(samplePoint(i+r(),j+r(),W),r)*(1.f/perLamp);
        }
    });
    double fuel[3]={};
    ofstream unlit("direct.rgb",ios::binary),lit("path.rgb",ios::binary);
    for(int j=0;j<H;j++)for(int i=0;i<W;i++){
        const float x=(i+.5f)*.25f-.5f,y=(j+.5f)*.25f-.5f;
        V sky,one,two;
        float ws=0.f;
        // Smooth the low-frequency diffuse transport without losing contact edges.
        for(int m=max(0,int(y)-2);m<=min(N/2-1,int(y)+3);m++)
            for(int n=max(0,int(x)-2);n<=min(N-1,int(x)+3);n++){
                float w=expf(-.40f*((x-n)*(x-n)+(y-m)*(y-m)));
                const auto &b=bounce[m*N+n];
                sky=sky+b.dome*w;one=one+b.first*w;two=two+b.second*w;ws+=w;
            }
        V a=base[j*W+i]+sky*(1/ws),b=one*(1/ws),c=two*(1/ws);
        fuel[0]+=energy(a);fuel[1]+=energy(b);fuel[2]+=energy(c);
        pixel(unlit,a);pixel(lit,a+b+c);
    }
    auto t1=chrono::steady_clock::now();
    cout<<"{\"table_triangles\":"<<table<<",\"proxy_triangles\":"<<int(faces.size())-table
        <<",\"area_lights\":"<<lamps.size()<<",\"light_samples_per_texel\":"<<lamps.size()*perLamp
        <<",\"indirect_grid\":["<<N<<","<<N/2<<"],\"paths_per_cell\":"<<paths
        <<",\"paths\":"<<N*N/2*paths<<",\"mean_linear_luma_by_bounce\":["<<fuel[0]/(W*H)
        <<","<<fuel[1]/(W*H)<<","<<fuel[2]/(W*H)<<"],\"threads\":2,\"seconds\":"
        <<chrono::duration<double>(t1-t0).count()<<"}\n";
}
