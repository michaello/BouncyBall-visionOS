#pragma once
#include "Court.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/PointLightComponent.h"
#include "Serialization/JsonReader.h"
#include "Serialization/JsonSerializer.h"

namespace rally {
struct Moving {
    UInstancedStaticMeshComponent* Batch;
    int32 Index;
    FTransform Start;
    FString Id;
    void update(double T) const {
        FTransform Pose=Start;
        auto Point=Pose.GetLocation();
        if(Id.StartsWith(TEXT("rain-")))Point.Z=10+FMath::Fmod(Point.Z-10+100000-760*T,500.);
        if(Id.StartsWith(TEXT("steam-")))Point.Z+=32*FMath::Sin(T+Point.X*.01);
        if(Id.StartsWith(TEXT("taxi-")))Point.Y+=600*FMath::Sin(T*.42);
        Pose.SetLocation(Point);
        Batch->UpdateInstanceTransform(Index,Pose,true,true,true);
    }
};
inline FVector vectorField(const TSharedPtr<FJsonObject>& O,const TCHAR* Key){
    const auto& A=O->GetArrayField(Key);
    return {A[0]->AsNumber(),A[1]->AsNumber(),A[2]->AsNumber()};
}
inline void street(AActor* OwnerObject,UCameraComponent* Eye,TArray<Moving>& Motion){
    FString Phase=TEXT("A"),View=TEXT("player");
    FParse::Value(FCommandLine::Get(),TEXT("Phase="),Phase);
    FParse::Value(FCommandLine::Get(),TEXT("View="),View);
    FString Recipe;
    TSharedPtr<FJsonObject> Scene;
    FFileHelper::LoadFileToString(Recipe,*(FPaths::ProjectContentDir()/TEXT("Evidence/recipe.json")));
    auto Reader=TJsonReaderFactory<>::Create(Recipe);
    if(!FJsonSerializer::Deserialize(Reader,Scene))UE_LOG(LogTemp,Fatal,TEXT("Corrupt scene recipe"));
    if(!FParse::Param(FCommandLine::Get(),TEXT("XRHand"))){
        for(auto& Item:Scene->GetArrayField(TEXT("cameras"))){
            auto Camera=Item->AsObject();
            if(Camera->GetStringField(TEXT("id"))!=View)continue;
            auto P=vectorField(Camera,TEXT("eye"));
            Eye->SetWorldLocationAndRotation(P,(vectorField(Camera,TEXT("target"))-P).Rotation());
            Eye->SetFieldOfView(Camera->GetNumberField(TEXT("horizontalFov")));
        }
    }
    if(Phase==TEXT("A"))return;
    auto* Cube=LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Cube.Cube"));
    TMap<FString,UInstancedStaticMeshComponent*> Batches;
    for(auto& Item:Scene->GetArrayField(TEXT("assets"))){
        auto O=Item->AsObject();
        bool Dynamic=O->GetStringField(TEXT("phase"))==TEXT("C");
        if(Dynamic && Phase==TEXT("B"))continue;
        auto Key=O->GetStringField(TEXT("material"));
        auto*& Batch=Batches.FindOrAdd(Key);
        if(!Batch){
            auto Mat=Scene->GetObjectField(TEXT("materials"))->GetObjectField(Key);
            auto Color=vectorField(Mat,TEXT("color"))*(1.+Mat->GetNumberField(TEXT("glow")));
            Batch=NewObject<UInstancedStaticMeshComponent>(OwnerObject);
            Batch->SetStaticMesh(Cube);
            Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
            Batch->SetMaterial(0,tint(Batch,FLinearColor(Color.X,Color.Y,Color.Z)));
            Batch->RegisterComponent();
        }
        FTransform Pose(FQuat::Identity,vectorField(O,TEXT("position")),vectorField(O,TEXT("scale")));
        int32 Index=Batch->AddInstance(Pose,true);
        if(Dynamic)Motion.Add(Moving{Batch,Index,Pose,O->GetStringField(TEXT("id"))});
    }
    for(auto& Item:Scene->GetArrayField(TEXT("lights"))){
        auto O=Item->AsObject();
        auto* Lamp=NewObject<UPointLightComponent>(OwnerObject);
        Lamp->RegisterComponent();
        Lamp->SetWorldLocation(vectorField(O,TEXT("position")));
        auto RGB=vectorField(O,TEXT("color"));
        Lamp->SetLightColor(FLinearColor(RGB.X,RGB.Y,RGB.Z));
        Lamp->SetIntensity(O->GetNumberField(TEXT("intensity")));
        Lamp->SetAttenuationRadius(550);
        Lamp->SetCastShadows(false);
    }
}
}
