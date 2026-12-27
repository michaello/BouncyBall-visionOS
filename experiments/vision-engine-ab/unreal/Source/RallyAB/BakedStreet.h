#pragma once
#include "Camera/CameraComponent.h"
#include "Court.h"
#include "Engine/Texture2D.h"
#include "ImageUtils.h"

namespace rally {
// The three sRGB atlases already contain indirect light and highlights.
// Use unlit geometry and avoid applying eye adaptation and film grading twice.
inline void bakedExposure(UCameraComponent* Eye){
    auto& Post=Eye->PostProcessSettings;
    Post.bOverride_AutoExposureMethod=true;
    Post.AutoExposureMethod=AEM_Manual;
    Post.bOverride_AutoExposureApplyPhysicalCameraExposure=true;
    Post.AutoExposureApplyPhysicalCameraExposure=false;
    Post.bOverride_AutoExposureBias=true;
    Post.AutoExposureBias=0;
    Post.bOverride_VignetteIntensity=true;
    Post.VignetteIntensity=0;
    Post.bOverride_ToneCurveAmount=true;
    Post.ToneCurveAmount=0;
    Post.bOverride_ExpandGamut=true;
    Post.ExpandGamut=0;
    Post.bOverride_BloomIntensity=true;
    Post.BloomIntensity=0;
}

inline void loadCity(AActor* OwnerObject){
    auto* Shader=LoadObject<UMaterialInterface>(nullptr,TEXT("/Engine/EngineMaterials/EmissiveTexturedMaterial.EmissiveTexturedMaterial"));
    if(!Shader)UE_LOG(LogTemp,Fatal,TEXT("Missing cooked EmissiveTexturedMaterial"));
    const FString Directory=FPaths::ProjectContentDir()/TEXT("Evidence");
    for(int32 Layer=0;Layer<3;++Layer){
        TArray<uint8> Bytes;
        if(!FFileHelper::LoadFileToArray(Bytes,*(Directory/FString::Printf(TEXT("city%d.bin"),Layer))))
            UE_LOG(LogTemp,Fatal,TEXT("Missing city mesh %d"),Layer);
        FMemoryReader Data(Bytes);
        int32 VertexCount=0,IndexCount=0;
        Data<<VertexCount<<IndexCount;
        if(VertexCount<=0 || IndexCount<=0 || IndexCount%3 || IndexCount>MAX_int32/2 ||
           8LL+20LL*VertexCount+4LL*IndexCount!=Bytes.Num())
            UE_LOG(LogTemp,Fatal,TEXT("Bad city header %d"),Layer);
        TArray<FVector> Vertices;
        TArray<FVector2D> UV;
        Vertices.Reserve(VertexCount);
        UV.Reserve(VertexCount);
        for(int32 I=0;I<VertexCount;++I){
            float X=0,Y=0,Z=0,U=0,V=0;
            Data<<X<<Y<<Z<<U<<V;
            Vertices.Emplace(100.*X,100.*Z,100.*Y);
            UV.Emplace(U,V);
        }
        // Basis reflection converts right-handed source winding to Unreal winding.
        // The single-sheet shop signs need a reverse face for the opposite approach.
        TArray<int32> Indices;
        Indices.Reserve(Layer==1 ? 2*IndexCount : IndexCount);
        for(int32 I=0;I<IndexCount;I+=3){
            int32 A=0,B=0,C=0;
            Data<<A<<B<<C;
            if(!Vertices.IsValidIndex(A)||!Vertices.IsValidIndex(B)||!Vertices.IsValidIndex(C))
                UE_LOG(LogTemp,Fatal,TEXT("Bad city triangle %d in layer %d"),I/3,Layer);
            Indices.Append({A,B,C});
            if(Layer==1)Indices.Append({C,B,A});
        }
        if(Data.IsError())UE_LOG(LogTemp,Fatal,TEXT("Damaged city mesh %d"),Layer);

        TArray<uint8> Compressed;
        if(!FFileHelper::LoadFileToArray(Compressed,*(Directory/FString::Printf(TEXT("atlas%d.jpg"),Layer))))
            UE_LOG(LogTemp,Fatal,TEXT("Missing city atlas %d"),Layer);
        auto* Atlas=FImageUtils::ImportBufferAsTexture2D(Compressed);
        if(!Atlas)UE_LOG(LogTemp,Fatal,TEXT("Cannot decode atlas %d"),Layer);
        auto* Part=NewObject<UProceduralMeshComponent>(OwnerObject);
        Part->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        Part->SetCastShadow(false);
        Part->CreateMeshSection(0,Vertices,Indices,TArray<FVector>(),UV,TArray<FColor>(),TArray<FProcMeshTangent>(),false);
        auto* Surface=UMaterialInstanceDynamic::Create(Shader,Part);
        const FName MapName(TEXT("Texture"));
        Surface->SetTextureParameterValue(MapName,Atlas);
        if(Surface->K2_GetTextureParameterValue(MapName)!=Atlas)
            UE_LOG(LogTemp,Fatal,TEXT("Failed to bind emissive atlas %d"),Layer);
        Part->SetMaterial(0,Surface);
        Part->RegisterComponent();
        UE_LOG(LogTemp,Display,TEXT("AB baked %d vertices=%d triangles=%d atlas=%dx%d"),
            Layer,VertexCount,Indices.Num()/3,Atlas->GetSizeX(),Atlas->GetSizeY());
    }
}
}
