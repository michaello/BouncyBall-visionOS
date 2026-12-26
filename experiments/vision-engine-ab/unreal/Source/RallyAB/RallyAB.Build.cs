using UnrealBuildTool;
public class RallyAB : ModuleRules
{
    public RallyAB(ReadOnlyTargetRules target) : base(target)
    {
        PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
        PublicDependencyModuleNames.AddRange(new[] { "Core", "CoreUObject", "Engine", "InputCore", "HeadMountedDisplay", "XRBase", "ProceduralMeshComponent", "Json" });
    }
}
