; 自动获取管理员权限
if not A_IsAdmin
{
    Run *RunAs "%A_ScriptFullPath%"
    ExitApp
}

#NoEnv
#SingleInstance Force

#NoEnv
#SingleInstance Force
SendMode Input
SetBatchLines, -1
SetKeyDelay, -1, -1
SetWinDelay, 0
SetControlDelay, 0
SetWorkingDir %A_ScriptDir%

Global RegRoot := "HKCU\Software\消息连发器"
Global HotkeyDict := {}
Global CycleList := []
Global CycleIndex := 1
Global DefaultIniFile := A_ScriptDir . "\消息连发器.ini"
Global IniFile := DefaultIniFile
Global CurrentConfigPath := IniFile
Global SelectedRowIndex := 0
Global CurrentCycleKey := ""
Global MasterToggleKey := ""
Global NextItemID := 1
Global MainGuiHwnd := 0
Global HotkeysSuspended := false
Global LastLibraryRow := 0
Global LastCycleRow := 0
Global AppEnabled := 1
Global EnterBeforeMsg := 1
Global EnterAfterMsg := 1

; ==============================
; 1. 图形界面
; ==============================
Gui, Font, s10 norm, Microsoft YaHei

Gui, Add, Text, x10 y8, 当前配置：
Gui, Add, Text, x82 y8 w386 vCurrentConfigFile, %IniFile%
Gui, Add, Button, x478 y5 w108 h26 gSaveConfigAs, 配置另存为
Gui, Add, Button, x592 y5 w108 h26 gLoadConfigFile, 加载配置

Gui, Font, s10 bold, Microsoft YaHei
Gui, Add, Text, x10 y38, 1. 消息库
Gui, Font, s10 norm, Microsoft YaHei
Gui, Add, ListView, x10 y58 w400 h198 vMyListView gMyListView Grid NoSort, ID|说明|消息|快捷键
LV_ModifyCol(1, 0), LV_ModifyCol(2, 100), LV_ModifyCol(3, 200), LV_ModifyCol(4, 80)

Gui, Font, s10 bold, Microsoft YaHei
Gui, Add, Text, x420 y38, 2. 循环序列
Gui, Font, s10 norm, Microsoft YaHei
Gui, Add, ListView, x420 y58 w288 h128 Grid NoSort vCycleListView gCycleListView, 顺序|ID|说明|消息
LV_ModifyCol(1, 40), LV_ModifyCol(2, 0), LV_ModifyCol(3, 80), LV_ModifyCol(4, 110)

Gui, Font, s10 bold, Microsoft YaHei
Gui, Add, GroupBox, x420 y192 w288 h148, 循环功能
Gui, Font, s10 norm, Microsoft YaHei
Gui, Add, Text, x430 y210 w268, 每按一次依次发送下一条消息
Gui, Add, Button, x430 y232 w118 h26 gAddToCycle, 从库添加到循环
Gui, Add, Button, x558 y232 w140 h26 gRemoveFromCycle, 从循环删除
Gui, Add, Button, x430 y264 w268 h24 gClearCycle, 清空循环
Gui, Add, Text, x430 y294, 循环触发键:
Gui, Add, Hotkey, x510 y291 w120 vInputCycleKey gCycleKeyChanged
Gui, Add, Text, x430 y318 w268 cGray, 聚焦后按 Backspace 可清空

Gui, Font, s10 bold, Microsoft YaHei
Gui, Add, GroupBox, x420 y348 w288 h178, 全局设置
Gui, Font, s10 norm, Microsoft YaHei
Gui, Add, Text, x430 y368, 连发器开关热键:
Gui, Add, Hotkey, x540 y365 w100 vInputMasterToggleKey gMasterKeyChanged
Gui, Add, Text, x430 y394 w268 cGray, 聚焦后按 Backspace 可清空
Gui, Add, Text, x430 y416, 当前状态:
Gui, Add, Text, x490 y416 w200 vAppStatusText, 【启用中】
Gui, Add, Checkbox, x430 y442 vEnterBeforeMsg Checked gSettingsChanged, 在消息前添加回车
Gui, Add, Checkbox, x430 y467 vEnterAfterMsg Checked gSettingsChanged, 在消息后添加回车
Gui, Add, Button, x430 y492 w120 h24 vToggleAppEnabledButton gToggleAppEnabled, 切换启用状态

Gui, Font, s10 bold, Microsoft YaHei
Gui, Add, GroupBox, x10 y268 w400 h258, 新增 / 编辑库条目
Gui, Font, s10 norm, Microsoft YaHei
Gui, Add, Text, x20 y288, 说明:
Gui, Add, Edit, x60 y283 w340 vInputDesc
Gui, Add, Text, x20 y318, 消息:
Gui, Add, Edit, x60 y313 w340 h118 vInputMsg Multi WantTab
Gui, Add, Text, x20 y442, 快捷键:
Gui, Add, Hotkey, x80 y437 w120 vInputHotkey gItemHotkeyChanged
Gui, Add, Text, x210 y440 w190 cGray, 聚焦后按 Backspace 可清空
Gui, Add, Button, x20 y468 w95 h26 gCancelEdit, 取消编辑
Gui, Add, Button, x125 y468 w85 h26 gAddToList vAddBtn, 存入库
Gui, Add, Button, x220 y468 w70 h26 gDeleteFromList Hidden vDeleteFromList, 删除
Gui, Add, Text, x20 y500 w380 h20 vEditStatus, 当前状态：新增条目

InitConfigOnStartup()
Gui, Show, w710 h538, 消息连发器
Gui +LastFound
MainGuiHwnd := WinExist()
OnMessage(0x20, "WM_SETCURSOR")
GuiControlGet, hLibLV, Hwnd, MyListView
GuiControlGet, hCycleLV, Hwnd, CycleListView
EnableListViewFullRowSelect(hLibLV)
EnableListViewFullRowSelect(hCycleLV)
UpdateAppStatusDisplay()
SetTimer, SyncHotkeyWithForeground, 250
SyncHotkeyWithForeground()
return

; ==============================
; 配置路径（注册表，对用户透明）
; ==============================

ReadSavedConfigPath() {
    global RegRoot, DefaultIniFile
    RegRead, saved, %RegRoot%, ConfigPath
    if (ErrorLevel || saved = "")
        return ""
    return saved
}

SaveConfigPathRegistry() {
    global RegRoot, IniFile, CurrentConfigPath
    RegWrite, REG_SZ, %RegRoot%, ConfigPath, %IniFile%
    RegWrite, REG_SZ, %RegRoot%, Initialized, 1
    CurrentConfigPath := IniFile
    UpdateConfigPathDisplay()
}

IniWriteValue(val, iniPath, section, key) {
    if (val = "")
        val := A_Space
    IniWrite, %val%, %iniPath%, %section%, %key%
}

IniReadText(iniPath, section, key, default := "") {
    IniRead, v, %iniPath%, %section%, %key%, %default%
    if (v = "ERROR" || v = A_Space)
        return ""
    return v
}

ValidateConfigFile(path) {
    if (!FileExist(path))
        return "NOTFOUND"
    FileGetSize, fSize, %path%
    if (fSize = 0)
        return "OK"
    IniRead, tc, %path%, Settings, TotalCount,
    if (tc != "ERROR")
        return "OK"
    IniRead, cc, %path%, Cycle, Count,
    if (cc != "ERROR")
        return "OK"
    IniRead, id1, %path%, Item1, ID,
    if (id1 != "ERROR")
        return "OK"
    FileRead, content, %path%
    if (ErrorLevel)
        return "INVALID"
    if (InStr(content, "[Settings]") || InStr(content, "[Cycle]") || InStr(content, "[Item1]"))
        return "OK"
    if (RegExMatch(content, "m)^\s*\["))
        return "OK"
    return "INVALID"
}

CreateNewConfig(path) {
    global DefaultIniFile
    if (path = "")
        path := DefaultIniFile
    SplitPath, path, , dir
    if (dir != "" && !FileExist(dir))
        FileCreateDir, %dir%
    IniWrite, 0, %path%, Settings, TotalCount
    IniWrite, 1, %path%, Settings, NextItemID
    IniWrite, 1, %path%, Settings, EnterBefore
    IniWrite, 1, %path%, Settings, EnterAfter
    IniWrite, 1, %path%, Settings, AppEnabled
    IniWriteValue("", path, "Settings", "MasterToggleKey")
    IniWrite, 0, %path%, Cycle, Count
    IniWriteValue("", path, "Cycle", "Hotkey")
    return path
}

PromptFirstRun() {
    global IniFile, DefaultIniFile
    MsgBox, 4, 首次使用, 欢迎使用消息连发器！`n`n点击「是」在默认位置新建配置文件：`n%DefaultIniFile%`n`n点击「否」加载已有配置文件
    IfMsgBox, Yes
        IniFile := CreateNewConfig(DefaultIniFile)
    Else
        if (!PickConfigFileLoop("请选择要加载的配置文件。"))
            IniFile := CreateNewConfig(DefaultIniFile)
    return true
}

PromptConfigLoadError(reasonText) {
    global IniFile, DefaultIniFile
    MsgBox, 4, 配置文件, %reasonText%`n`n点击「是」新建默认配置文件`n点击「否」选择其他已有配置文件
    IfMsgBox, Yes
        IniFile := CreateNewConfig(DefaultIniFile)
    Else
        if (!PickConfigFileLoop("请选择要加载的配置文件。"))
            return false
    return true
}

PickConfigFileLoop(introText) {
    global IniFile, DefaultIniFile
    if (introText != "")
        MsgBox, 64, 配置文件, %introText%
    Loop {
        FileSelectFile, picked, 3, %DefaultIniFile%, 选择配置文件, INI 配置文件 (*.ini)
        if (picked = "")
            return false
        err := ValidateConfigFile(picked)
        if (err = "NOTFOUND") {
            MsgBox, 48, 错误, 文件不存在，请重新选择。
            continue
        }
        if (err = "INVALID") {
            MsgBox, 48, 错误, 配置文件格式无效，请重新选择。
            continue
        }
        IniFile := picked
        return true
    }
}

InitConfigOnStartup() {
    global IniFile, DefaultIniFile, CurrentConfigPath
    saved := ReadSavedConfigPath()
    if (saved = "") {
        PromptFirstRun()
    } else {
        IniFile := saved
        err := ValidateConfigFile(IniFile)
        if (err = "NOTFOUND")
            PromptConfigLoadError("上次使用的配置文件不存在：`n" . IniFile)
        else if (err = "INVALID")
            PromptConfigLoadError("上次使用的配置文件格式错误：`n" . IniFile)
    }
    CurrentConfigPath := IniFile
    SaveConfigPathRegistry()
    LoadConfig()
}

EnsureConfigWritable() {
    global IniFile, DefaultIniFile
    err := ValidateConfigFile(IniFile)
    if (err = "OK")
        return true
    if (err = "NOTFOUND")
        return PromptConfigLoadError("当前配置文件不存在或已被删除：`n" . IniFile)
    if (err = "INVALID")
        return PromptConfigLoadError("当前配置文件格式错误：`n" . IniFile)
    return false
}

; ==============================
; 热键冲突检测
; ==============================

GetHotkeyConflict(key, ignoreMaster := false, ignoreCycle := false, ignoreLibRow := 0) {
    global MasterToggleKey, CurrentCycleKey, InputCycleKey
    if (key = "")
        return ""
    if (!ignoreMaster && MasterToggleKey != "" && key = MasterToggleKey)
        return "与「连发器开关热键」冲突"
    cycleKey := CurrentCycleKey
    if (cycleKey = "" && InputCycleKey != "")
        cycleKey := InputCycleKey
    if (!ignoreCycle && cycleKey != "" && key = cycleKey)
        return "与「循环触发键」冲突"
    Gui, ListView, MyListView
    Loop % LV_GetCount() {
        if (ignoreLibRow = A_Index)
            continue
        LV_GetText(k, A_Index, 4)
        if (k != "" && k = key)
            return "与消息库第 " . A_Index . " 条快捷键冲突"
    }
    return ""
}

RejectHotkeyAssignment(newKey, ignoreMaster, ignoreCycle, ignoreLibRow, revertControl, oldValue) {
    conflict := GetHotkeyConflict(newKey, ignoreMaster, ignoreCycle, ignoreLibRow)
    if (conflict = "")
        return true
    MsgBox, 48, 快捷键冲突, %conflict%`n无法设置该快捷键，请更换其他按键。
    if (revertControl != "")
        GuiControl,, %revertControl%, %oldValue%
    return false
}

EnableListViewFullRowSelect(hwnd) {
    LVM_SETEXTENDEDLISTVIEWSTYLE := 0x1036
    LVS_EX_FULLROWSELECT := 0x20
    LVS_EX_ONECLICKACTIVATE := 0x40
    exStyle := LVS_EX_FULLROWSELECT | LVS_EX_ONECLICKACTIVATE
    SendMessage, %LVM_SETEXTENDEDLISTVIEWSTYLE%, %exStyle%, %exStyle%,, ahk_id %hwnd%
}

GetLibraryRow() {
    global SelectedRowIndex, LastLibraryRow
    if (SelectedRowIndex > 0)
        return SelectedRowIndex
    if (LastLibraryRow > 0)
        return LastLibraryRow
    Gui, ListView, MyListView
    row := LV_GetNext(0, "Select")
    if (!row)
        row := LV_GetNext(0, "Focused")
    if (row > 0)
        LastLibraryRow := row
    return row
}

GetCycleRow() {
    global LastCycleRow
    Gui, ListView, CycleListView
    row := LV_GetNext(0, "Select")
    if (!row)
        row := LV_GetNext(0, "Focused")
    if (!row && LastCycleRow > 0)
        row := LastCycleRow
    return row
}

UpdateAppStatusDisplay() {
    global AppEnabled
    ; 1. 更新状态文字及颜色
    if (AppEnabled) {
        Gui, Font, c00AA00 bold ; 绿色
        GuiControl, Font, AppStatusText
        GuiControl,, AppStatusText, 【启用中】
        GuiControl,, ToggleAppEnabledButton, 停止运行 ; 2. 修改按钮文字
    } else {
        Gui, Font, cFF0000 bold ; 红色
        GuiControl, Font, AppStatusText
        GuiControl,, AppStatusText, 【已禁用】
        GuiControl,, ToggleAppEnabledButton, 开始运行 ; 2. 修改按钮文字
    }
    
    if (!IsMainGuiForeground())
        SyncHotkeyWithForeground()
}

UpdateConfigPathDisplay() {
    global CurrentConfigPath
    shortPath := CurrentConfigPath
    if (StrLen(shortPath) > 50)
        shortPath := "..." . SubStr(shortPath, -47)
    GuiControl,, CurrentConfigFile, %shortPath%
}

UpdateDeleteButtonVisibility() {
    global SelectedRowIndex
    if (SelectedRowIndex > 0)
        GuiControl, Show, DeleteFromList
    else
        GuiControl, Hide, DeleteFromList
}

GuiActivate:
    SyncHotkeyWithForeground()
return

GuiDeactivate:
    SetTimer, SyncHotkeyWithForeground, -50
return

GuiMinimize:
    SetTimer, SyncHotkeyWithForeground, -50
return

GuiRestore:
    SyncHotkeyWithForeground()
return

SyncHotkeyWithForeground() {
    global HotkeysSuspended
    if (IsMainGuiForeground()) {
        if (!HotkeysSuspended)
            Gosub, SuspendHotkeys
    } else {
        if (HotkeysSuspended)
            Gosub, EnableRegisteredHotkeys
    }
}

; ==============================
; 2. 列表交互
; ==============================

MyListView:
    if (A_GuiEvent = "ColClick" || A_GuiEvent = "ColDblClick")
        return
    if (A_GuiEvent = "Normal") {
        row := A_EventInfo + 0
        if (row > 0) {
            global SelectedRowIndex
            SelectedRowIndex := row
            Gosub, SelectLibraryRow
        }
        return
    }
    if (A_GuiEvent = "Click" || A_GuiEvent = "DoubleClick")
        SetTimer, LoadClickedLibraryRow, -15
return

LoadClickedLibraryRow:
    Gui, ListView, MyListView
    row := LV_GetNext(0, "Focused")
    if (!row)
        row := LV_GetNext(0, "Select")
    if (row > 0) {
        global SelectedRowIndex
        SelectedRowIndex := row
        Gosub, SelectLibraryRow
    }
return

CycleListView:
    if (A_GuiEvent = "Normal" || A_GuiEvent = "Click") {
        global LastCycleRow
        row := A_EventInfo + 0
        if (row < 1) {
            Gui, ListView, CycleListView
            row := LV_GetNext(0, "Focused")
        }
        if (row > 0)
            LastCycleRow := row
    }
return

SelectLibraryRow:
    global SelectedRowIndex, LastLibraryRow
    Gui, ListView, MyListView
    row := SelectedRowIndex
    if (row < 1)
        return
    LastLibraryRow := row
    LV_Modify(row, "Select Focus")
    Gosub, SuspendHotkeys
    LoadRowForEdit(row)
    UpdateDeleteButtonVisibility()
return

LoadRowForEdit(row) {
    Gui, ListView, MyListView
    if (row < 1 || row > LV_GetCount())
        return
    LV_GetText(tDesc, row, 2)
    LV_GetText(tMsg, row, 3)
    LV_GetText(tKey, row, 4)
    GuiControl,, InputDesc, %tDesc%
    GuiControl, Text, InputMsg, %tMsg%
    GuiControl,, InputHotkey, %tKey%
    GuiControl,, AddBtn, 更新条目
    GuiControl,, EditStatus, 当前状态：编辑第 %row% 条
}

SettingsChanged:
    Gui, Submit, NoHide
    global EnterBeforeMsg, EnterAfterMsg
    EnterBeforeMsg := EnterBeforeMsg ? 1 : 0
    EnterAfterMsg := EnterAfterMsg ? 1 : 0
    if (EnsureConfigWritable())
        Gosub, AutoSave
return

MasterKeyChanged:
    Gui, Submit, NoHide
    global MasterToggleKey
    oldKey := MasterToggleKey
    newKey := InputMasterToggleKey
    if (newKey = oldKey)
        return
    if (!RejectHotkeyAssignment(newKey, true, false, 0, "InputMasterToggleKey", oldKey))
        return
    if (oldKey != "")
        Hotkey, %oldKey%, Off, UseErrorLevel
    MasterToggleKey := newKey
    if (EnsureConfigWritable())
        Gosub, AutoSave
    SyncHotkeyWithForeground()
return

CycleKeyChanged:
    Gui, Submit, NoHide
    global CurrentCycleKey
    oldKey := CurrentCycleKey
    newKey := InputCycleKey
    if (newKey = oldKey)
        return
    if (!RejectHotkeyAssignment(newKey, false, true, 0, "InputCycleKey", oldKey))
        return
    if (oldKey != "")
        Hotkey, %oldKey%, Off, UseErrorLevel
    CurrentCycleKey := newKey
    if (EnsureConfigWritable())
        Gosub, AutoSave
return

ItemHotkeyChanged:
    Gui, Submit, NoHide
    global SelectedRowIndex
    if (SelectedRowIndex < 1)
        return
    LV_GetText(oldKey, SelectedRowIndex, 4)
    newKey := InputHotkey
    if (newKey = oldKey)
        return
    if (!RejectHotkeyAssignment(newKey, false, false, SelectedRowIndex, "InputHotkey", oldKey))
        return
return

ToggleAppEnabled:
    global AppEnabled
    AppEnabled := AppEnabled ? 0 : 1
    UpdateAppStatusDisplay()
    if (EnsureConfigWritable())
        Gosub, AutoSave
return

AddToList:
    global SelectedRowIndex, NextItemID
    Gui, Submit, NoHide
    if (!EnsureConfigWritable())
        return
    if (InputHotkey != "" && !RejectHotkeyAssignment(InputHotkey, false, false, SelectedRowIndex, "InputHotkey", "")) {
        if (SelectedRowIndex > 0) {
            LV_GetText(oldK, SelectedRowIndex, 4)
            GuiControl,, InputHotkey, %oldK%
        } else
            GuiControl,, InputHotkey,
        return
    }
    Gui, ListView, MyListView
    if (InputDesc = "" || InputMsg = "") {
        MsgBox, 48, 提示, 说明和消息不能为空！
        return
    }
    if (SelectedRowIndex = 0) {
        itemID := NextItemID
        NextItemID += 1
        LV_Add("", itemID, InputDesc, InputMsg, InputHotkey)
    } else {
        LV_GetText(itemID, SelectedRowIndex, 1)
        LV_Modify(SelectedRowIndex, "", itemID, InputDesc, InputMsg, InputHotkey)
        SyncCycleFromItemChange(itemID, InputDesc, InputMsg)
    }
    Gosub, AutoSave
    Gosub, ResetEditState
return

DeleteFromList:
    global SelectedRowIndex, LastLibraryRow
    row := GetLibraryRow()
    if (!row || SelectedRowIndex = 0) {
        MsgBox, 48, 提示, 请先在消息库中单击选中要删除的条目！
        return
    }
    if (!EnsureConfigWritable())
        return
    Gui, ListView, MyListView
    LV_GetText(tDesc, row, 2)
    MsgBox, 4, 确认删除, 确定删除「%tDesc%」吗？
    IfMsgBox, No
        return
    LV_GetText(itemID, row, 1)
    LV_Delete(row)
    RemoveFromCycleByItemID(itemID)
    SelectedRowIndex := 0
    LastLibraryRow := 0
    Gosub, AutoSave
    Gosub, ResetEditState
return

AddToCycle:
    Gui, ListView, MyListView
    row := LV_GetNext(0, "Select")
    if (!row)
        row := LV_GetNext(0, "Focused")
    if (!row) {
        MsgBox, 48, 提示, 请先在左侧消息库中选中一条，再点击「从库添加到循环」。
        return
    }
    if (!EnsureConfigWritable())
        return
    LV_GetText(itemID, row, 1)
    LV_GetText(tDesc, row, 2)
    LV_GetText(tMsg, row, 3)
    Gui, ListView, CycleListView
    LV_Add("", LV_GetCount() + 1, itemID, tDesc, tMsg)
    Gosub, AutoSave
return

RemoveFromCycle:
    row := GetCycleRow()
    if (!row) {
        MsgBox, 48, 提示, 请先选中要删除的循环条目！
        return
    }
    if (!EnsureConfigWritable())
        return
    Gui, ListView, CycleListView
    LV_Delete(row)
    global LastCycleRow
    LastCycleRow := 0
    RenumberCycleList()
    Gosub, AutoSave
return

ClearCycle:
    MsgBox, 4, 确认, 确定清空整个循环序列吗？
    IfMsgBox, No
        return
    if (!EnsureConfigWritable())
        return
    Gui, ListView, CycleListView
    LV_Delete()
    Gosub, AutoSave
return

CancelEdit:
    Gosub, ResetEditState
return

ResetEditState:
    global SelectedRowIndex
    SelectedRowIndex := 0
    GuiControl,, AddBtn, 存入库
    GuiControl,, EditStatus, 当前状态：新增条目
    GuiControl,, InputDesc,
    GuiControl,, InputMsg,
    GuiControl,, InputHotkey,
    Gui, ListView, MyListView
    row := LV_GetNext(0, "Select")
    if (row)
        LV_Modify(row, "-Select")
    UpdateDeleteButtonVisibility()
return

; ==============================
; 3. 热键管理
; ==============================

IsMainGuiForeground() {
    global MainGuiHwnd
    if (!MainGuiHwnd)
        return false
    WinGet, fgHwnd, ID, A
    return (fgHwnd = MainGuiHwnd)
}

DisableAllHotkeys:
    global HotkeyDict, CurrentCycleKey, MasterToggleKey
    for key, val in HotkeyDict {
        if (key != "")
            Hotkey, %key%, Off, UseErrorLevel
    }
    if (CurrentCycleKey != "")
        Hotkey, %CurrentCycleKey%, Off, UseErrorLevel
    if (MasterToggleKey != "")
        Hotkey, %MasterToggleKey%, Off, UseErrorLevel
return

SuspendHotkeys:
    global HotkeysSuspended
    HotkeysSuspended := true
    Gosub, DisableAllHotkeys
return

EnableRegisteredHotkeys:
    global HotkeyDict, CurrentCycleKey, MasterToggleKey, HotkeysSuspended, AppEnabled
    ; 已禁用时只保留开关热键，避免拦截记事本等程序的正常按键
    if (AppEnabled) {
        for key, val in HotkeyDict {
            if (key != "")
                Hotkey, %key%, TriggerHotkey, On, UseErrorLevel
        }
        if (CurrentCycleKey != "")
            Hotkey, %CurrentCycleKey%, TriggerCycle, On, UseErrorLevel
    }
    if (MasterToggleKey != "")
        Hotkey, %MasterToggleKey%, ToggleAppEnabledHotkey, On, UseErrorLevel
    HotkeysSuspended := false
return

RebuildHotkeyData:
    global HotkeyDict, CycleList, CycleIndex, MasterToggleKey, CurrentCycleKey
    Gosub, DisableAllHotkeys
    HotkeyDict := {}
    CycleList := []
    CycleIndex := 1
    Gui, Submit, NoHide
    MasterToggleKey := InputMasterToggleKey
    CurrentCycleKey := InputCycleKey
    Gui, ListView, MyListView
    Loop % LV_GetCount() {
        LV_GetText(k, A_Index, 4)
        LV_GetText(c, A_Index, 3)
        if (k != "")
            HotkeyDict[k] := c
    }
    Gui, ListView, CycleListView
    Loop % LV_GetCount() {
        LV_GetText(c, A_Index, 4)
        CycleList.Push(c)
    }
    SyncHotkeyWithForeground()
return

UnregisterAllHotkeys:
    Gosub, DisableAllHotkeys
    global HotkeyDict, CurrentCycleKey
    HotkeyDict := {}
    CurrentCycleKey := ""
    CycleList := []
    CycleIndex := 1
return

; ==============================
; 4. 发送逻辑
; ==============================

TriggerHotkey:
    if (IsMainGuiForeground())
        return
    if (!AppEnabled)
        return
    code := HotkeyDict[A_ThisHotkey]
    if (code != "")
        SendChatMsg(code)
return

TriggerCycle:
    if (IsMainGuiForeground())
        return
    if (!AppEnabled)
        return
    if (CycleList.Length() = 0)
        return
    targetCode := CycleList[CycleIndex]
    SendChatMsg(targetCode)
    CycleIndex := (CycleIndex >= CycleList.Length()) ? 1 : CycleIndex + 1
return

ToggleAppEnabledHotkey:
    if (IsMainGuiForeground())
        return
    global AppEnabled, IniFile
    AppEnabled := AppEnabled ? 0 : 1
    SetTimer, RefreshStatusAfterToggle, -1
return

RefreshStatusAfterToggle:
    global IniFile, AppEnabled
    UpdateAppStatusDisplay()
    if (FileExist(IniFile))
        IniWrite, %AppEnabled%, %IniFile%, Settings, AppEnabled
    ; 完全重建热键状态（会先禁用再按AppEnabled状态重新启用）
    Gosub, RebuildHotkeyData
    ; 如果在后台，确保热键立即生效
    if (!IsMainGuiForeground()) {
        Gosub, EnableRegisteredHotkeys
    }
    ; 显示提示
    statusText := AppEnabled ? "已启用消息连发器" : "已禁用消息连发器"
    CoordMode, ToolTip, Screen
    ToolTipX := A_ScreenWidth // 2 - 70
    ToolTipY := A_ScreenHeight * 0.8
    ToolTip, %statusText%, %ToolTipX%, %ToolTipY%
    SetTimer, RemoveToolTip, 1500
    return

RemoveToolTip:
    ToolTip
    SetTimer, RemoveToolTip, Off
return

SendChatMsg(msg) {
    global AppEnabled, EnterBeforeMsg, EnterAfterMsg
    if (msg = "" || !AppEnabled)
        return
    if (EnterBeforeMsg) {
        Send, {Enter}
        Sleep, 30
    }
    SendInput, {Text}%msg%
    if (EnterAfterMsg) {
        Sleep, 20
        Send, {Enter}
        Sleep, 50
    }
}

; ==============================
; 5. 配置读写
; ==============================

LoadConfig() {
    global NextItemID, IniFile, HotkeysSuspended
    global HotkeyDict, CycleList, CurrentCycleKey, CycleIndex
    global MasterToggleKey, AppEnabled, EnterBeforeMsg, EnterAfterMsg
    HotkeysSuspended := false
    Gosub, UnregisterAllHotkeys
    Gui, ListView, MyListView
    LV_Delete()
    Gui, ListView, CycleListView
    LV_Delete()
    if (!FileExist(IniFile)) {
        UpdateConfigPathDisplay()
        UpdateAppStatusDisplay()
        UpdateDeleteButtonVisibility()
        return
    }
    err := ValidateConfigFile(IniFile)
    if (err = "INVALID") {
        if (!PromptConfigLoadError("配置文件格式错误，无法加载。"))
            return
    }
    IniRead, TotalCount, %IniFile%, Settings, TotalCount, 0
    IniRead, maxID, %IniFile%, Settings, NextItemID, 1
    IniRead, eb, %IniFile%, Settings, EnterBefore, 1
    IniRead, ea, %IniFile%, Settings, EnterAfter, 1
    IniRead, en, %IniFile%, Settings, AppEnabled, 1
    mtk := IniReadText(IniFile, "Settings", "MasterToggleKey")
    NextItemID := maxID + 0
    if (NextItemID < 1)
        NextItemID := 1
    EnterBeforeMsg := (eb = "ERROR" || eb = "") ? 1 : eb
    EnterAfterMsg := (ea = "ERROR" || ea = "") ? 1 : ea
    AppEnabled := (en = "ERROR" || en = "") ? 1 : en
    MasterToggleKey := mtk
    GuiControl,, EnterBeforeMsg, %EnterBeforeMsg%
    GuiControl,, EnterAfterMsg, %EnterAfterMsg%
    GuiControl,, InputMasterToggleKey, %MasterToggleKey%
    if (TotalCount > 0) {
        maxFound := 0
        Loop, %TotalCount% {
            IniRead, id, %IniFile%, Item%A_Index%, ID,
            id += 0
            if (id > maxFound)
                maxFound := id
        }
        if (maxFound >= NextItemID)
            NextItemID := maxFound + 1
    }
    Gui, ListView, MyListView
    Loop, %TotalCount% {
        IniRead, id, %IniFile%, Item%A_Index%, ID,
        IniRead, d, %IniFile%, Item%A_Index%, Desc,
        IniRead, c, %IniFile%, Item%A_Index%, Code,
        k := IniReadText(IniFile, "Item" . A_Index, "Key")
        if (d = "ERROR")
            d := ""
        if (c = "ERROR")
            c := ""
        if (d != "" || c != "") {
            LV_Add("", id, d, c, k)
            if (k != "")
                HotkeyDict[k] := c
        }
    }
    IniRead, CycleCount, %IniFile%, Cycle, Count, 0
    cKey := IniReadText(IniFile, "Cycle", "Hotkey")
    GuiControl,, InputCycleKey, %cKey%
    CurrentCycleKey := cKey
    Gui, ListView, CycleListView
    Loop, %CycleCount% {
        IniRead, seq, %IniFile%, Cycle, Seq%A_Index%,
        IniRead, id, %IniFile%, Cycle, ID%A_Index%,
        IniRead, sd, %IniFile%, Cycle, Desc%A_Index%,
        IniRead, sc, %IniFile%, Cycle, Code%A_Index%,
        if (sc = "ERROR")
            sc := ""
        if (sd = "ERROR")
            sd := ""
        if (sc != "" || sd != "") {
            LV_Add("", seq, id, sd, sc)
            CycleList.Push(sc)
        }
    }
    UpdateConfigPathDisplay()
    UpdateAppStatusDisplay()
    UpdateDeleteButtonVisibility()
    SyncHotkeyWithForeground()
}

AutoSave:
    global IniFile, NextItemID, AppEnabled, EnterBeforeMsg, EnterAfterMsg, MasterToggleKey, CurrentCycleKey
    SplitPath, IniFile, , iniDir
    if (iniDir != "" && !FileExist(iniDir))
        FileCreateDir, %iniDir%
    Gui, Submit, NoHide
    MasterToggleKey := InputMasterToggleKey
    CurrentCycleKey := InputCycleKey
    EnterBeforeMsg := EnterBeforeMsg ? 1 : 0
    EnterAfterMsg := EnterAfterMsg ? 1 : 0
    Gui, ListView, MyListView
    count := LV_GetCount()
    Loop, %count% {
        LV_GetText(id, A_Index, 1)
        LV_GetText(d, A_Index, 2)
        LV_GetText(c, A_Index, 3)
        LV_GetText(k, A_Index, 4)
        IniWrite, %id%, %IniFile%, Item%A_Index%, ID
        IniWrite, %d%, %IniFile%, Item%A_Index%, Desc
        IniWrite, %c%, %IniFile%, Item%A_Index%, Code
        IniWriteValue(k, IniFile, "Item" . A_Index, "Key")
    }
    IniWrite, %count%, %IniFile%, Settings, TotalCount
    IniWrite, % NextItemID, %IniFile%, Settings, NextItemID
    IniWrite, %EnterBeforeMsg%, %IniFile%, Settings, EnterBefore
    IniWrite, %EnterAfterMsg%, %IniFile%, Settings, EnterAfter
    IniWrite, %AppEnabled%, %IniFile%, Settings, AppEnabled
    IniWriteValue(MasterToggleKey, IniFile, "Settings", "MasterToggleKey")
    Gui, ListView, CycleListView
    cCount := LV_GetCount()
    Loop, %cCount% {
        LV_GetText(seq, A_Index, 1)
        LV_GetText(id, A_Index, 2)
        LV_GetText(d, A_Index, 3)
        LV_GetText(c, A_Index, 4)
        IniWrite, %seq%, %IniFile%, Cycle, Seq%A_Index%
        IniWrite, %id%, %IniFile%, Cycle, ID%A_Index%
        IniWrite, %d%, %IniFile%, Cycle, Desc%A_Index%
        IniWrite, %c%, %IniFile%, Cycle, Code%A_Index%
    }
    IniWrite, %cCount%, %IniFile%, Cycle, Count
    IniWriteValue(InputCycleKey, IniFile, "Cycle", "Hotkey")
    SaveConfigPathRegistry()
    Gosub, RebuildHotkeyData
return

SaveConfigAs:
    if (!EnsureConfigWritable())
        return
    Gosub, AutoSave
    global IniFile, CurrentConfigPath
    FileSelectFile, newPath, S16, %A_ScriptDir%, 配置另存为, INI 配置文件 (*.ini)
    if (newPath = "")
        return
    if (!InStr(newPath, ".ini"))
        newPath .= ".ini"
    FileCopy, %IniFile%, %newPath%, 1
    if (ErrorLevel) {
        MsgBox, 48, 错误, 另存为失败，请检查目标路径是否可写。
        return
    }
    MsgBox, 64, 提示, 配置已另存为：`n%newPath%`n`n当前使用的配置路径未改变：`n%CurrentConfigPath%
return

LoadConfigFile:
    if (!PickConfigFileLoop("请选择要加载的配置文件。"))
        return
    global IniFile, CurrentConfigPath
    err := ValidateConfigFile(IniFile)
    if (err = "NOTFOUND") {
        PromptConfigLoadError("所选配置文件不存在。")
        return
    }
    if (err = "INVALID") {
        PromptConfigLoadError("所选配置文件格式错误。")
        return
    }
    SaveConfigPathRegistry()
    Gosub, ResetEditState
    LoadConfig()
    MsgBox, 64, 提示, 已切换并加载配置：`n%IniFile%
return

SyncCycleFromItemChange(itemID, newDesc, newMsg) {
    Gui, ListView, CycleListView
    Loop % LV_GetCount() {
        LV_GetText(cycleItemID, A_Index, 2)
        if (cycleItemID = itemID) {
            LV_GetText(seq, A_Index, 1)
            LV_Modify(A_Index, "", seq, itemID, newDesc, newMsg)
        }
    }
}

RemoveFromCycleByItemID(itemID) {
    Gui, ListView, CycleListView
    Loop % LV_GetCount() {
        i := LV_GetCount() - A_Index + 1
        LV_GetText(cycleItemID, i, 2)
        if (cycleItemID = itemID)
            LV_Delete(i)
    }
    RenumberCycleList()
}

RenumberCycleList() {
    Gui, ListView, CycleListView
    Loop % LV_GetCount() {
        LV_GetText(id, A_Index, 2)
        LV_GetText(d, A_Index, 3)
        LV_GetText(c, A_Index, 4)
        LV_Modify(A_Index, "", A_Index, id, d, c)
    }
}

GuiClose:
    if (EnsureConfigWritable())
        Gosub, AutoSave
    ExitApp

WM_SETCURSOR(wParam, lParam, msg, hwnd) {
    global MainGuiHwnd
    if (hwnd = MainGuiHwnd) {
        DllCall("SetCursor", "ptr", DllCall("LoadCursor", "ptr", 0, "ptr", 32512, "ptr"))
        return true
    }
    return false
}