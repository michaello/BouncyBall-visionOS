#pragma once
#include "ProceduralMeshComponent.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "Serialization/MemoryReader.h"
#include "Misc/FileHelper.h"

namespace rally {
inline UMaterialInstanceDynamic* tint(UObject* OwnerObject,FLinearColor Color){
    auto* Base=LoadObject<UMaterialInterface>(nullptr,TEXT("/Engine/BasicShapes/BasicShapeMaterial.BasicShapeMaterial"));
    auto* Surface=UMaterialInstanceDynamic::Create(Base,OwnerObject);
    Surface->SetVectorParameterValue(TEXT("Color"),Color);
    return Surface;
}
inline void mesh(UProceduralMeshComponent* Part,const FString& File){
    TArray<uint8> Bytes;
    if(!FFileHelper::LoadFileToArray(Bytes,*(FPaths::ProjectContentDir()/TEXT("Evidence")/File)))
        UE_LOG(LogTemp,Fatal,TEXT("Missing authored asset %s"),*File);
    FMemoryReader Data(Bytes);
    int32 Sections=0;
    Data<<Sections;
    for(int32 I=0; I<Sections; ++I){
        int32 VertexCount=0,IndexCount=0;
        float R=0,G=0,B=0;
        Data<<VertexCount<<IndexCount<<R<<G<<B;
        TArray<FVector> Points,Normals;
        TArray<int32> Indices;
        for(int32 J=0;J<VertexCount;++J){
            float X=0,Y=0,Z=0;
            Data<<X<<Y<<Z;
            Points.Emplace(X,Y,Z);
        }
        Normals.Init(FVector::ZeroVector,VertexCount);
        for(int32 J=0;J<IndexCount;J+=3){
            int32 A=0,C=0,D=0;
            Data<<A<<C<<D;
            Indices.Append({A,C,D});
            const auto N=FVector::CrossProduct(Points[D]-Points[A],Points[C]-Points[A]).GetSafeNormal();
            Normals[A]+=N; Normals[C]+=N; Normals[D]+=N;
        }
        for(auto& N:Normals)N.Normalize();
        Part->CreateMeshSection(I,Points,Indices,Normals,TArray<FVector2D>(),TArray<FColor>(),TArray<FProcMeshTangent>(),false);
        Part->SetMaterial(I,tint(Part,FLinearColor(R,G,B)));
    }
    if(Data.IsError()||Data.Tell()!=Bytes.Num()||Sections<=0)
        UE_LOG(LogTemp,Fatal,TEXT("Damaged authored asset %s"),*File);
}
}
