#pragma once
#include "BakedStreet.h"
#include "Engine/Texture2D.h"
#include "ImageUtils.h"
#include "Kismet/GameplayStatics.h"
#include "Sound/SoundWaveProcedural.h"
#include "Components/InstancedStaticMeshComponent.h"
#include "Components/PointLightComponent.h"
#include "Serialization/JsonReader.h"
#include "Serialization/JsonSerializer.h"

namespace rally {
inline bool usesHand(){
#if defined(PLATFORM_VISIONOS) && PLATFORM_VISIONOS
    return true;
#else
    return FParse::Param(FCommandLine::Get(),TEXT("XRHand"));
#endif
}
struct Moving {
    UStaticMeshComponent* Batch;
    int32 Index;
    FTransform Start;
    FString Id;
    void move(const FTransform& Transform) const {
        if(Index==INDEX_NONE)Batch->SetWorldTransform(Transform);
        else CastChecked<UInstancedStaticMeshComponent>(Batch)->UpdateInstanceTransform(Index,Transform,true,true,true);
    }
    void update(double T) const {
        FTransform Pose=Start;
        auto Point=Pose.GetLocation();
        if(Id.StartsWith(TEXT("rain-")))Point.Z=10+FMath::Fmod(Point.Z-10+100000-760*T,500.);
        if(Id.StartsWith(TEXT("steam-")))Point.Z+=32*FMath::Sin(T+Point.X*.01);
        if(Id.StartsWith(TEXT("taxi-")))Point.Y+=600*FMath::Sin(T*.42);
        Pose.SetLocation(Point);
        move(Pose);
    }
};
inline FVector vectorField(const TSharedPtr<FJsonObject>& O,const TCHAR* Key){
    const auto& A=O->GetArrayField(Key);
    return {A[0]->AsNumber(),A[1]->AsNumber(),A[2]->AsNumber()};
}
struct Edits {
    TArray<Moving> Sign;
    UPointLightComponent* Lamp=nullptr;
};
inline void street(AActor* OwnerObject,UCameraComponent* Eye,UStaticMeshComponent* Ball,TArray<Moving>& Motion,Edits& Changes){
    FString Phase=usesHand()?TEXT("C"):TEXT("A"),View=TEXT("player");
    FParse::Value(FCommandLine::Get(),TEXT("Phase="),Phase);
    FParse::Value(FCommandLine::Get(),TEXT("View="),View);
    FString Recipe;
    TSharedPtr<FJsonObject> Scene;
    FFileHelper::LoadFileToString(Recipe,*(FPaths::ProjectContentDir()/TEXT("Evidence/recipe.json")));
    auto Reader=TJsonReaderFactory<>::Create(Recipe);
    if(!FJsonSerializer::Deserialize(Reader,Scene))UE_LOG(LogTemp,Fatal,TEXT("Corrupt scene recipe"));
    if(!rally::usesHand()){
        Eye->SetAspectRatio(16.f/9.f);
        Eye->SetConstraintAspectRatio(false);
        Eye->bOverrideAspectRatioAxisConstraint=true;
        Eye->SetAspectRatioAxisConstraint(EAspectRatioAxisConstraint::AspectRatio_MaintainXFOV);
        for(auto& Item:Scene->GetArrayField(TEXT("cameras"))){
            auto Camera=Item->AsObject();
            if(Camera->GetStringField(TEXT("id"))!=View)continue;
            auto P=vectorField(Camera,TEXT("eye"));
            Eye->SetWorldLocationAndRotation(P,(vectorField(Camera,TEXT("target"))-P).Rotation());
            Eye->SetFieldOfView(Camera->GetNumberField(TEXT("horizontalFov")));
        }
    }
    if(Phase==TEXT("A"))return;
    bool Baked=false;
    Scene->TryGetBoolField(TEXT("baked"),Baked);
    if(Baked){
        bakedExposure(Eye);
        loadCity(OwnerObject);
        // The 40 mm ball crosses deep shadow on both sides of the net.
        // Give it a stable, warm ivory value against asphalt and the dark table.
        auto* Ivory=LoadObject<UMaterialInterface>(nullptr,TEXT("/Engine/EngineMaterials/EmissiveMeshMaterial.EmissiveMeshMaterial"));
        if(!Ivory)UE_LOG(LogTemp,Fatal,TEXT("Missing ball material"));
        auto* Shell=UMaterialInstanceDynamic::Create(Ivory,Ball);
        Shell->SetVectorParameterValue(TEXT("Color"),FLinearColor(.98f,.87f,.68f));
        Ball->SetMaterial(0,Shell);
        // The lightmap is unlit. These two small pools affect moving equipment only.
        for(int32 Side : {-1,1}){
            auto* Fill=NewObject<UPointLightComponent>(OwnerObject);
            Fill->RegisterComponent();
            Fill->SetWorldLocation(FVector(-243,Side*116,157));
            Fill->SetLightColor(Side<0 ? FLinearColor(1.f,.44f,.39f) : FLinearColor(.28f,.68f,1.f));
            Fill->SetIntensity(3900);
            Fill->SetCastShadows(false);
            Fill->SetAttenuationRadius(484);
        }
        UE_LOG(LogTemp,Display,TEXT("AB baked static: sign and light edit timings unavailable"));
        if(Phase==TEXT("B"))return;
    }
    if(Phase==TEXT("C") || Phase==TEXT("D")){
        TArray<uint8> Rain;
        if(!FFileHelper::LoadFileToArray(Rain,*(FPaths::ProjectContentDir()/TEXT("Evidence/rain.pcm"))) || Rain.IsEmpty()){
            UE_LOG(LogTemp,Fatal,TEXT("Missing rain ambience"));
        }
        auto* Wave=NewObject<USoundWaveProcedural>(OwnerObject);
        Wave->SetSampleRate(24000);
        Wave->NumChannels=1;
        Wave->Duration=INDEFINITELY_LOOPING_DURATION;
        Wave->QueueAudio(Rain.GetData(),Rain.Num());
        Wave->OnSoundWaveProceduralUnderflow.BindLambda([Samples=MoveTemp(Rain)](USoundWaveProcedural* Source,int32){
            Source->QueueAudio(Samples.GetData(),Samples.Num());
        });
        UGameplayStatics::PlaySoundAtLocation(OwnerObject,Wave,vectorField(Scene->GetObjectField(TEXT("audio")),TEXT("position")));
    }
    auto* Cube=LoadObject<UStaticMesh>(nullptr,TEXT("/Engine/BasicShapes/Cube.Cube"));
    TMap<FString,UInstancedStaticMeshComponent*> Batches;
    for(auto& Item:Scene->GetArrayField(TEXT("assets"))){
        auto O=Item->AsObject();
        if(Baked && !O->GetStringField(TEXT("id")).StartsWith(TEXT("rain-")))continue;
        bool Dynamic=O->GetStringField(TEXT("phase"))==TEXT("C");
        if(Dynamic && Phase==TEXT("B"))continue;
        auto Key=O->GetStringField(TEXT("material"));
        auto Mat=Scene->GetObjectField(TEXT("materials"))->GetObjectField(Key);
        // The stock emissive shaders do not support instancing on Metal.
        const bool Separate=Mat->GetBoolField(TEXT("texture")) || Mat->GetNumberField(TEXT("glow"))>0;
        auto*& Group=Batches.FindOrAdd(Key);
        UStaticMeshComponent* Batch=Separate?nullptr:Group;
        if(!Batch){
            auto Color=vectorField(Mat,TEXT("color"))*(1.+Mat->GetNumberField(TEXT("glow")));
            if(Separate)Batch=NewObject<UStaticMeshComponent>(OwnerObject);
            else {
                Group=NewObject<UInstancedStaticMeshComponent>(OwnerObject);
                Batch=Group;
            }
            Batch->SetStaticMesh(Cube);
            Batch->SetCollisionEnabled(ECollisionEnabled::NoCollision);
            if(Mat->GetBoolField(TEXT("texture"))){
                auto* Shader=LoadObject<UMaterialInterface>(nullptr,TEXT("/Engine/EngineMaterials/EmissiveTexturedMaterial.EmissiveTexturedMaterial"));
                auto* Wet=FImageUtils::ImportFileAsTexture2D(FPaths::ProjectContentDir()/TEXT("Evidence/wet.png"));
                if(!Shader || !Wet) UE_LOG(LogTemp,Fatal,TEXT("Missing wet street material"));
                auto* Road=UMaterialInstanceDynamic::Create(Shader,Batch);
                Road->SetTextureParameterValue(TEXT("Texture"),Wet);
                Batch->SetMaterial(0,Road);
            } else if(Mat->GetNumberField(TEXT("glow"))>0){
                auto* Shader=LoadObject<UMaterialInterface>(nullptr,TEXT("/Engine/EngineMaterials/EmissiveMeshMaterial.EmissiveMeshMaterial"));
                if(!Shader) UE_LOG(LogTemp,Fatal,TEXT("Missing sign material"));
                auto* Glow=UMaterialInstanceDynamic::Create(Shader,Batch);
                Glow->SetVectorParameterValue(TEXT("Color"),FLinearColor(Color.X,Color.Y,Color.Z));
                Batch->SetMaterial(0,Glow);
            } else {
                Batch->SetMaterial(0,tint(Batch,FLinearColor(Color.X,Color.Y,Color.Z)));
            }
            Batch->RegisterComponent();
        }
        FTransform Pose(FQuat::Identity,vectorField(O,TEXT("position")),vectorField(O,TEXT("scale")));
        int32 Index=INDEX_NONE;
        if(Separate)Batch->SetWorldTransform(Pose);
        else Index=Group->AddInstance(Pose,true);
        if(O->GetStringField(TEXT("id")).StartsWith(TEXT("sign01-"))){
            Changes.Sign.Add(Moving{Batch,Index,Pose,Key});
        }
        if(Dynamic)Motion.Add(Moving{Batch,Index,Pose,O->GetStringField(TEXT("id"))});
    }
    if(Baked){
        UE_LOG(LogTemp,Display,TEXT("AB animated rain=%d"),Motion.Num());
        return;
    }
    int32 Count=0;
    for(auto& Item:Scene->GetArrayField(TEXT("lights"))){
        if(Count++ >= (Phase==TEXT("D") ? 2 : 5))break;
        auto O=Item->AsObject();
        auto* Lamp=NewObject<UPointLightComponent>(OwnerObject);
        Lamp->RegisterComponent();
        if(!Changes.Lamp)Changes.Lamp=Lamp;
        Lamp->SetWorldLocation(vectorField(O,TEXT("position")));
        auto RGB=vectorField(O,TEXT("color"));
        Lamp->SetLightColor(FLinearColor(RGB.X,RGB.Y,RGB.Z));
        Lamp->SetIntensity(O->GetNumberField(TEXT("intensity")));
        Lamp->SetAttenuationRadius(550);
        Lamp->SetCastShadows(false);
    }
}
}
