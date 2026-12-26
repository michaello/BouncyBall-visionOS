using UnrealBuildTool;
public class RallyABEditorTarget : TargetRules
{
    public RallyABEditorTarget(TargetInfo target) : base(target)
    {
        Type = TargetType.Editor;
        DefaultBuildSettings = BuildSettingsVersion.Latest;
        ExtraModuleNames.Add("RallyAB");
    }
}
