-- @id today
-- @name Мой день
-- @version 1.0.0
-- @permissions calendar.read, notes.read, notes.write, tasks.read, tasks.write

local m = memento
local day = m.calendar and m.calendar.on(m.date)
local notes = m.notes and m.notes.search("Дневник/") or {}
local tasks = m.tasks.list and m.tasks.list() or {}
local controls = {}
local action
local function button(id, label, kind, target, text)
  controls[#controls+1] = {kind="button", id=id, label=label}
  if m.event == id then
    action = {kind=kind, target=target, text=text}
  end
end

if day then
  button("calendar", "Календарь", "calendar.open", m.date)
  if day.daily or m.access["notes.write"] then
    button("daily", "Заметка дня", "calendar.daily", m.date)
  end
end
if m.access["tasks.write"] then
  button("add", "Запланировать обзор", "tasks.create", m.date, "Подвести итоги дня")
  for i=1,#tasks do
    local task = tasks[i]
    if not task.done and (task.start == m.date or task.due == m.date) then
      button("done", "Завершить первую задачу", "tasks.complete", task.id)
      break
    end
  end
end
local detail = day and ("На сегодня · " .. day.count) or "Разрешите доступ к календарю"
if m.notes then detail = detail .. "   ·   Записей в дневнике · " .. #notes end
return m.panel {
  kind="text", title="Мой день", detail=detail,
  controls=controls, action=action
}
