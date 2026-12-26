#pragma once
#include "CoreMinimal.h"
#include "GameFramework/Pawn.h"
#include "GameFramework/GameModeBase.h"
#include "Kernel.h"
#include "Camera/CameraComponent.h"
#include "Street.h"
#include "RallyPawn.generated.h"

UCLASS()
class ARallyPawn : public APawn {
    GENERATED_BODY()
public:
    ARallyPawn();
    void BeginPlay() override;
    void Tick(float delta) override;
private:
    UPROPERTY() TObjectPtr<class UCameraComponent> Eye;
    UPROPERTY() TObjectPtr<class UMotionControllerComponent> Hand;
    UPROPERTY() TObjectPtr<class UStaticMeshComponent> Ball;
    UPROPERTY() TObjectPtr<class UProceduralMeshComponent> Paddle;
    UPROPERTY() TObjectPtr<class UProceduralMeshComponent> Table;
    rally::Game Game;
    rally::Edits Changes;
    rally::Pose Bat=rally::input({-122,0,96},{0,0,.7071067811865475,.7071067811865475});
    TArray<rally::Frame> Frames;
    int32 FrameIndex=0;
    TArray<rally::Moving> Motion;
    double Bank=0,Time=0;
    bool Scripted=false;
    FString CaptureBase;
    int32 RenderStep=-90;
    double LastFrame=0;
    FString Timings;
};

UCLASS()
class ARallyMode : public AGameModeBase {
    GENERATED_BODY()
public:
    ARallyMode();
};
