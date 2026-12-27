#include "RallyPawn.h"
#include "UnrealClient.h"
#include "Engine/GameViewportClient.h"
#include "Engine/World.h"
#include "HAL/IConsoleManager.h"
#include "RenderingThread.h"
#include "RHICommandList.h"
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
    FParse::Value(FCommandLine::Get(),TEXT("CaptureBase="),CaptureBase);
    Eye->SetPostProcessBlendWeight(1.f);
    Eye->PostProcessSettings.bOverride_MotionBlurAmount=true;
    Eye->PostProcessSettings.MotionBlurAmount=0.f;
    if(!CaptureBase.IsEmpty()){
        // The sampled poses are 250 ms apart. Temporal accumulation produces
        // false duplicates of a fast paddle even with motion blur disabled.
        if(auto* AA=IConsoleManager::Get().FindConsoleVariable(TEXT("r.AntiAliasingMethod")))
            AA->Set(1,ECVF_SetByCode);
        GAreScreenMessagesEnabled=false;
        GScreenMessagesRestoreState=false;
        if(auto* Viewport=GetWorld()->GetGameViewport())Viewport->SetEnabledStats(TArray<FString>());
    }
    Scripted=FParse::Param(FCommandLine::Get(),TEXT("Scripted"));
    Eye->SetRelativeLocation(FVector(0,0,160));
    Eye->SetRelativeRotation(FRotator(-18,0,0));
    if(rally::usesHand()){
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
    Light->SetIntensity(8800);
    Light->SetSourceRadius(24.f);
    Light->SetAttenuationRadius(650);
    rally::street(this,Eye,Ball,Motion,Changes);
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
    } else if(PC && !Scripted && !rally::usesHand()){
        Bat.p.z += Delta*(int(PC->IsInputKeyDown(EKeys::D))-int(PC->IsInputKeyDown(EKeys::A)));
        Bat.p.y += Delta*(int(PC->IsInputKeyDown(EKeys::W))-int(PC->IsInputKeyDown(EKeys::S)));
        Valid=true;
    }
    // Replay advances by the same 30 physics ticks per rendered sample as the Mac lab.
    if(!CaptureBase.IsEmpty()){
        // Measure serial completion of the previous frame, including engine tick overhead.
        if(Frames.Num()){
            ENQUEUE_RENDER_COMMAND(RallyFrameComplete)([](FRHICommandListImmediate& Commands){
                Commands.SubmitAndBlockUntilGPUIdle();
            });
            FlushRenderingCommands();
        }
        double Now=FPlatformTime::Seconds();
        if(RenderStep>=0 && RenderStep<240 && Frames.Num()){
            Timings+=FString::Printf(TEXT("%d,%.6f\n"),FrameIndex,(Now-LastFrame)*1000.);
        }
        const double ElapsedMs=(Now-LastFrame)*1000.;
        LastFrame=Now;
        ++RenderStep;
        if(RenderStep>=240 && Frames.Num() && Changes.Lamp && RenderStep<243){
            if(RenderStep==240){
                for(const auto& Part:Changes.Sign){
                    FTransform Placement=Part.Start;
                    Placement.AddToTranslation(FVector(0,0,20));
                    Part.move(Placement);
                }
            } else if(RenderStep==241){
                UE_LOG(LogTemp,Display,TEXT("AB sign %d %.6f"),Changes.Sign.Num(),ElapsedMs);
                Changes.Lamp->SetIntensity(Changes.Lamp->Intensity*0.8f);
            } else {
                UE_LOG(LogTemp,Display,TEXT("AB light %.6f"),ElapsedMs);
            }
            return;
        }
        if(RenderStep>=240){
            UE_LOG(LogTemp,Display,TEXT("AB peak %llu"),static_cast<unsigned long long>(FPlatformMemory::GetStats().PeakUsedPhysical));
            FFileHelper::SaveStringToFile(Timings,*(CaptureBase+TEXT(".csv")),FFileHelper::EEncodingOptions::ForceUTF8WithoutBOM);
            FPlatformMisc::RequestExit(false);
            return;
        }
        if(Frames.Num()){
            FrameIndex=FMath::Max(RenderStep,0)*30;
            Time=FrameIndex/120.;
            Delta=0;
        } else {
            Delta=1.f/120.f;
        }
        if(RenderStep==20 || RenderStep==120 || RenderStep==220){
            FString File=FString::Printf(TEXT("%s-%d.png"),*CaptureBase,RenderStep/4);
            FScreenshotRequest::RequestScreenshot(File,false,false);
        }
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
