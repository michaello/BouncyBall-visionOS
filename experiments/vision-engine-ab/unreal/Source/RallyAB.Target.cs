using UnrealBuildTool;
public class RallyABTarget : TargetRules
{
    public RallyABTarget(TargetInfo target) : base(target)
    {
        Type = TargetType.Game;
        DefaultBuildSettings = BuildSettingsVersion.Latest;
        ExtraModuleNames.Add("RallyAB");
    }
}
