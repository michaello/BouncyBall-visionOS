#include "RallyPawn.h"
#include "Camera/CameraComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Engine/StaticMesh.h"
#include "GameFramework/PlayerController.h"
#include "MotionControllerComponent.h"
#include "Serialization/JsonReader.h"
#include "Serialization/JsonSerializer.h"
#include "Misc/FileHelper.h"
#include "Court.h"
#include "Components/PointLightComponent.h"

IMPLEMENT_PRIMARY_GAME_MODULE(FDefaultGameModuleImpl, RallyAB, "RallyAB");

static FVector Position(rally::Vec P){return FVector(P.x,P.y,P.z);}
static rally::Vec Triple(const TArray<TSharedPtr<FJsonValue>>& V){
    return {V[0]->AsNumber(),V[1]->AsNumber(),V[2]->AsNumber()};
}
ARallyMode::ARallyMode(){DefaultPawnClass=ARallyPawn::StaticClass();}
ARallyPawn::ARallyPawn(){
    PrimaryActorTick.bCanEverTick=true;
    SetRootComponent(CreateDefaultSubobject<USceneComponent>(TEXT("Origin")));
    Eye=CreateDefaultSubobject<UCameraComponent>(TEXT("Player"));
    Eye->SetupAttachment(GetRootComponent());
    Hand=CreateDefaultSubobject<UMotionControllerComponent>(TEXT("RightGrip"));
    Hand->SetupAttachment(GetRootComponent());
    Hand->SetTrackingMotionSource(FName(TEXT("Right")));
    Ball=CreateDefaultSubobject<UStaticMeshComponent>(TEXT("Ball"));
    Table=CreateDefaultSubobject<UProceduralMeshComponent>(TEXT("Table"));
    Table->SetupAttachment(GetRootComponent());
    Paddle=CreateDefaultSubobject<UProceduralMeshComponent>(TEXT("Paddle"));
    Ball->SetupAttachment(GetRootComponent());
    Paddle->SetupAttachment(GetRootComponent());
}
void ARallyPawn::BeginPlay(){
    Super::BeginPlay();
    SetActorLocationAndRotation(FVector(-200,0,0),FRotator::ZeroRotator);
    Scripted=FParse::Param(FCommandLine::Get(),TEXT("Scripted"));
    Eye->SetRelativeLocation(FVector(0,0,160));
    Eye->SetRelativeRotation(FRotator(-18,0,0));
    if(FParse::Param(FCommandLine::Get(),TEXT("XRHand"))){
        Eye->SetRelativeLocationAndRotation(FVector::ZeroVector,FRotator::ZeroRotator);
    }
    Ball->SetStaticMesh(LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Sphere.Sphere")));
    Ball->SetWorldScale3D(FVector(.04));
    Table->SetWorldLocation(FVector::ZeroVector);
    rally::mesh(Table,TEXT("FoldingTable.bin"));
    rally::mesh(Paddle,TEXT("AuthoredPaddle.bin"));
    auto* Light=NewObject<UPointLightComponent>(this);
    Light->RegisterComponent();
    Light->SetWorldLocation(FVector(-65,40,310));
    Light->SetIntensity(5500);
    Light->SetAttenuationRadius(650);
    rally::street(this,Eye,Motion);
    if(FParse::Param(FCommandLine::Get(),TEXT("Replay"))){
        TArray<FString> Lines;
        FFileHelper::LoadFileToStringArray(Lines,*(FPaths::ProjectContentDir()/TEXT("Evidence/rally.jsonl")));
        if(Lines.Num()!=7200) UE_LOG(LogTemp,Fatal,TEXT("Expected 7200 frames"));
        for(const FString& Line:Lines){
            TSharedPtr<FJsonObject> Row;
            auto Reader=TJsonReaderFactory<>::Create(Line);
            if(!FJsonSerializer::Deserialize(Reader,Row)||Row->GetIntegerField(TEXT("tick"))!=Frames.Num())
                UE_LOG(LogTemp,Fatal,TEXT("Broken replay"));
            auto& R=Row->GetArrayField(TEXT("rotation"));
            auto V=Triple(R);
            Frames.Add(rally::Frame{Triple(Row->GetArrayField(TEXT("ball"))),
                {Triple(Row->GetArrayField(TEXT("paddle"))),{V.x,V.y,V.z,R[3]->AsNumber()}}});
        }
    }
}
void ARallyPawn::Tick(float Delta){
    Super::Tick(Delta);
    APlayerController* PC=Cast<APlayerController>(GetController());
    bool Valid=Scripted;
    if(!Scripted && Hand->IsTracked()){
        auto P=Hand->GetComponentLocation();
        auto Q=Hand->GetComponentQuat();
        Bat=rally::input({P.X,P.Y,P.Z},{Q.X,Q.Y,Q.Z,Q.W});
        Valid=true;
    } else if(PC && !Scripted && !FParse::Param(FCommandLine::Get(),TEXT("XRHand"))){
        Bat.p.z += Delta*(int(PC->IsInputKeyDown(EKeys::D))-int(PC->IsInputKeyDown(EKeys::A)));
        Bat.p.y += Delta*(int(PC->IsInputKeyDown(EKeys::W))-int(PC->IsInputKeyDown(EKeys::S)));
        Valid=true;
    }
    Bank+=Delta;
    Time+=Delta;
    for(const auto& Object:Motion)Object.update(FMath::Fmod(Time,60.));
    while(Bank>=rally::Game::dt){
        Bank-=rally::Game::dt;
        if(Frames.Num()){FrameIndex=(FrameIndex+1)%Frames.Num();continue;}
        auto Event=Game.active?Game.tick(Bat,Valid):Game.serve();
        if(Event!=rally::Event::Idle){
            static const TCHAR* Labels[]={TEXT("idle"),TEXT("serve"),TEXT("bounce"),TEXT("return"),TEXT("reset")};
            UE_LOG(LogTemp,Display,TEXT("rally %s"),Labels[static_cast<int>(Event)]);
        }
    }
    auto View=rally::playback(Frames.Num()?Frames[FrameIndex]:rally::Frame{Game.ball,Bat});
    auto Q=View.paddle.q;
    Ball->SetWorldLocation(Position(View.ball));
    Paddle->SetVisibility(Valid || Frames.Num()>0);
    Paddle->SetWorldLocationAndRotation(Position(View.paddle.p),FQuat(Q.x,Q.y,Q.z,Q.w).GetNormalized());
}
