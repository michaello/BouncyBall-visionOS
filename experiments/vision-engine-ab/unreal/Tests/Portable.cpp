#include "Kernel.h"
#include <iostream>
#include <cassert>
using namespace rally;
static bool near(Vec a, Vec b){return (a-b).dot(a-b)<1e-8;}
static bool landed(bool enabled,double lateral){
    Game game;
    assert(game.serve()==Event::Serve);
    int hits=0,bounces=0;
    for(int i=0;i<240;i++){
        auto e=game.tick(input({-122,lateral,96},{0,0,.7071067811865475,.7071067811865475}),enabled);
        if(e==Event::Bounce)bounces++;
        if(e==Event::Return){assert(game.velocity.x>0 && bounces==1);hits++;}
        if(e==Event::Reset){
            assert(!game.active && !game.returned && bounces>0);
            assert(hits==0 || (hits==1 && bounces==2));
            return hits==1;
        }
    }
    assert(false);
    return false;
}
int main(){
    assert(landed(true,0));
    assert(!landed(true,40));
    assert(!landed(false,0));
    assert(near(world({1.37,0,-.7625}),{137,-76.25,76}));
    assert(!near(world({1.37,0,-.7625}),{137,76,-76.25}));
    int count=0,events=0;
    Frame f;
    auto &b=f.ball; auto &p=f.paddle.p; auto &q=f.paddle.q;
    int tick, n;
    while(std::cin>>tick>>b.x>>b.y>>b.z>>p.x>>p.y>>p.z>>q.x>>q.y>>q.z>>q.w>>n){
        assert(tick==count++);
        auto u=playback(f);
        assert(near(court(u.ball),b));
        assert(near(input(u.paddle.p,u.paddle.q).p,p));
        auto probe=Vec{.04,.03,-.02};
        assert(near(world(p+q.rotate(probe)),u.paddle.p+u.paddle.q.rotate({4,-2,3})));
        events+=n;
    }
    assert(count==7200 && events>0);
    std::cout<<"Replay: "<<count<<" poses, "<<events<<" events. Serve, bounce, swept return, second bounce, reset, off-axis miss, lost tracking and basis checks passed.\n";
}
