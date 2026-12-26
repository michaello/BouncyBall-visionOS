#pragma once
#include <cmath>
#include <algorithm>

namespace rally {
struct Vec {
    double x=0, y=0, z=0;
    Vec operator+(Vec b) const {return {x+b.x,y+b.y,z+b.z};}
    Vec operator-(Vec b) const {return {x-b.x,y-b.y,z-b.z};}
    Vec operator*(double s) const {return {x*s,y*s,z*s};}
    double dot(Vec b) const {return x*b.x+y*b.y+z*b.z;}
    Vec cross(Vec b) const {return {y*b.z-z*b.y,z*b.x-x*b.z,x*b.y-y*b.x};}
};
struct Quat {
    double x=0,y=0,z=0,w=1;
    Vec rotate(Vec v) const {
        Vec u{x,y,z};
        return v+u.cross(v*w+u.cross(v))*2;
    }
};
struct Pose {Vec p; Quat q;};
// Reflect the source basis to UE forward/right/up. The rotation axis is axial.
inline Vec world(Vec v){return {100*v.x,100*v.z,76+100*v.y};}
inline Vec court(Vec v){return {v.x/100,(v.z-76)/100,v.y/100};}
inline Quat swapAxes(Quat q){return {-q.x,-q.z,-q.y,q.w};}
inline Pose input(Vec centimeters,Quat rotation){return {court(centimeters),swapAxes(rotation)};}
struct Frame {Vec ball; Pose paddle;};
inline Frame playback(Frame v){return {world(v.ball),{world(v.paddle.p),swapAxes(v.paddle.q)}};}

enum class Event {Idle,Serve,Bounce,Return,Reset};
struct Game {
    static constexpr double dt=1.0/120;
    Vec ball{},velocity{};
    bool active=false, returned=false, tracking=false;
    Vec prior{};
    Event serve(){
        ball={1.14,.33,0}; velocity={-4,.36,0}; active=true; returned=false; tracking=false;
        return Event::Serve;
    }
    Event tick(Pose bat,bool valid){
        if(!active) return Event::Idle;
        Vec old=ball;
        velocity.y-=9.81*dt;
        ball=ball+velocity*dt;
        Event e=Event::Idle;
        if(old.y>.02 && ball.y<=.02 && std::abs(ball.x)<=1.37 && std::abs(ball.z)<=.7625){
            ball.y=.02+(.02-ball.y)*.88;
            velocity.y=-velocity.y*.88;
            e=Event::Bounce;
        }
        if(valid && !returned && ball.x<0){
            Vec n=bat.q.rotate({0,0,1});
            if(n.x<0)n=n*(-1);
            Vec a=old-(tracking?prior:bat.p), b=ball-bat.p;
            double start=n.dot(a),end=n.dot(b);
            if(start>.028 && end<=.028){
                Vec at=a+(b-a)*((start-.028)/(start-end));
                double u=at.dot(bat.q.rotate({1,0,0}))/.102;
                double v=at.dot(bat.q.rotate({0,1,0}))/.11;
                if(u*u+v*v<=1) {
                    velocity={4.4,1.24,std::clamp(3*n.z,-1.,1.)};
                    returned=true; e=Event::Return;
                }
            }
        }
        prior=bat.p; tracking=valid;
        if(ball.y<-.76 || std::abs(ball.x)>2.25){
            *this=Game{};
            return Event::Reset;
        }
        return e;
    }
};
}
