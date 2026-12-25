#include "phys.h"
#include <ctime>
#include <iostream>
#include <iomanip>
#include <vector>
using namespace ph;
using namespace std;

void vectorJSON(V3 a) {
    cout << '[' << a.x << ',' << a.y << ',' << a.z << ']';
}

int main() {
    string id, obstacle;
    V3 p,v,w;
    float speed, duration;
    constexpr int hz=240;
    constexpr float dt=1.f/hz;
    Tuning tune;
    tune.engineDefaults=false;
    tune.contactHertz=120;
    tune.allowSleep=false;
#ifdef JOLT_TEST
    for(float r:{.008f,.01f,.02f}) {
        auto world=makeWorld(tune);
        Mat mat;
        int body=world->sphere(Motion::Dynamic,r,{0,0,0},mat);
        float mass=world->mass(body);
        float impulse=.4f*mass*r*10;
        world->impulse(body,{0,impulse,0},{r,0,0});
        cerr << "spin " << r << ' ' << world->get(body).w.z << '\n';
    }
#endif
    int n=0;
    cout << setprecision(10) << "[";
    while (cin >> id >> obstacle >> p.x >> p.y >> p.z >> v.x >> v.y >> v.z
               >> w.x >> w.y >> w.z >> speed >> duration) {
        auto world=makeWorld(tune);
        Mat mat;
        mat.friction=.25f;
        mat.restitution=obstacle=="net" ? .16f : .92f;
        int paddle=-1;
        if (obstacle=="net") world->box(Motion::Static,{.009,.07625,.915},{0,.07625,0},{},mat);
        else if (obstacle=="paddle") paddle=world->box(Motion::Kinematic,{.01,.09,.085},{-.01,.25,0},{},mat);
        else world->box(Motion::Static,{1.37,.0125,.7625},{0,-.0125,0},{},mat);
        mat.density=80.57219f;
        mat.bullet=true;
        int ball=world->sphere(Motion::Dynamic,.02,p,mat);
        world->setVelocity(ball,v,w);
        vector<State> frames;
        frames.reserve(310);
        frames.push_back(world->get(ball));
        auto start=clock();
        for(int i=1;i<=lround(duration*hz+.499);++i) {
            if (paddle>=0) world->moveKinematic(paddle,{speed*i*dt-.01f,.25,0},{},dt);
            world->step(dt);
            frames.push_back(world->get(ball));
        }
        auto cpu=double(clock()-start)/CLOCKS_PER_SEC;
        if(n++) cout << ',';
        cout << R"({"id":")" << id << R"(","hz":240,"cpuSeconds":)" << cpu << R"(,"samples":[)";
        int i=0;
        for(auto f:frames) {
            if(i) cout << ',';
            cout << R"({"t":)" << i++*dt << R"(,"p":)";
            vectorJSON(f.p);
            cout << R"(,"v":)";
            vectorJSON(f.v);
            cout << R"(,"w":)";
            vectorJSON(f.w);
            cout << '}';
        }
        cout << "]}";
    }
    cout << "]\n";
    return n==59 ? 0 : 1;
}
