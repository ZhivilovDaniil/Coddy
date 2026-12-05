# Создаёт неподписанный файл быстрой команды «Coddy Энергорежим»:
# одно действие — «Режим энергосбережения: переключить».
import plistlib, sys
out = sys.argv[1]
wf = {
    "WFWorkflowClientVersion": "2605.0.5",
    "WFWorkflowMinimumClientVersion": 900,
    "WFWorkflowMinimumClientVersionString": "900",
    "WFWorkflowIcon": {"WFWorkflowIconStartColor": 4292093695, "WFWorkflowIconGlyphNumber": 59511},
    "WFWorkflowImportQuestions": [],
    "WFWorkflowInputContentItemClasses": [],
    "WFWorkflowTypes": [],
    "WFQuickActionSurfaces": [],
    "WFWorkflowHasShortcutInputVariables": False,
    "WFWorkflowActions": [{
        "WFWorkflowActionIdentifier": "is.workflow.actions.lowpowermode.set",
        "WFWorkflowActionParameters": {"operation": "Toggle", "OnValue": True},
    }],
}
with open(out, "wb") as f:
    plistlib.dump(wf, f, fmt=plistlib.FMT_BINARY)
