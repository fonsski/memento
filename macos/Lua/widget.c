#include "widget.h"
#include <stdlib.h>
#include <string.h>
#include <math.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"

typedef struct {
  const char *source, *date;
  int done, total;
  char *title, *detail;
  double *value;
  const char *event;
  WidgetField *state;
  WidgetControl *controls;
  void *context;
  WidgetLookup lookup;
  WidgetAction *action;
  int queries;
  size_t used;
} Render;

static void *limited(void *ud, void *ptr, size_t old, size_t size) {
  Render *r = ud;
  size_t base = r->used - (ptr ? old : 0);
  if (!size) {
    free(ptr);
    r->used = base;
    return NULL;
  }
  if (size > 1024 * 1024 - base) return NULL;
  void *next = realloc(ptr, size);
  if (next) r->used = base + size;
  return next;
}

static void stop(lua_State *L, lua_Debug *info) {
  luaL_error(L, "instruction limit");
}

static int widget(lua_State *L) {
  luaL_checktype(L, 1, LUA_TTABLE);
  lua_settop(L, 1);
  return 1;
}

static void field(lua_State *L, const char *key, char *out, size_t cap) {
  lua_getfield(L, -1, key);
  if (!(lua_isnil(L, -1) && (!strcmp(key,"detail") || !strcmp(key,"target") || !strcmp(key,"text")))) {
    size_t n;
    const char *s = luaL_checklstring(L, -1, &n);
    if (n >= cap || memchr(s, 0, n)) luaL_error(L, "invalid field");
    memcpy(out, s, n+1);
  }
  lua_pop(L, 1);
}

static int valid_key(const char *key) {
  return *key && !key[strspn(key, "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_-")];
}

static void read_controls(lua_State *L, WidgetControl *controls) {
  lua_getfield(L, -1, "controls");
  if (!lua_isnil(L, -1)) {
    luaL_checktype(L, -1, LUA_TTABLE);
    size_t count = lua_rawlen(L, -1);
    if (count > MAX_CONTROLS) luaL_error(L, "too many controls");
    lua_pushnil(L);
    while (lua_next(L, -2)) {
      if (!lua_isinteger(L, -2) || lua_tointeger(L, -2) < 1 ||
          (size_t)lua_tointeger(L, -2) > count) luaL_error(L, "expected array");
      lua_pop(L, 1);
    }
    for (size_t i = 0; i < count; ++i) {
      lua_rawgeti(L, -1, i + 1);
      luaL_checktype(L, -1, LUA_TTABLE);
      WidgetControl *c = &controls[i];
      char kind[16];
      field(L, "id", c->id, sizeof c->id);
      field(L, "label", c->label, sizeof c->label);
      field(L, "kind", kind, sizeof kind);
      if (!valid_key(c->id) || !*c->label) luaL_error(L, "invalid control");
      for (size_t j = 0; j < i; ++j)
        if (!strcmp(c->id, controls[j].id)) luaL_error(L, "duplicate id");
      c->toggle = !strcmp(kind, "toggle");
      if (c->toggle) {
        lua_getfield(L, -1, "active");
        luaL_checktype(L, -1, LUA_TBOOLEAN);
        c->active = lua_toboolean(L, -1);
        lua_pop(L, 1);
      } else if (strcmp(kind, "button")) {
        luaL_error(L, "unknown control");
      }
      lua_pop(L, 1);
    }
  }
  lua_pop(L, 1);
}

static void read_state(lua_State *L, WidgetField *state) {
  memset(state, 0, MAX_FIELDS * sizeof *state);
  int count = 0;
  lua_pushnil(L);
  while (lua_next(L, -2)) {
    if (count >= MAX_FIELDS) luaL_error(L, "too many fields");
    WidgetField *f = &state[count++];
    luaL_checktype(L, -2, LUA_TSTRING);
    luaL_checktype(L, -1, LUA_TNUMBER);
    size_t n;
    const char *key = lua_tolstring(L, -2, &n);
    f->number = lua_tonumber(L, -1);
    if (n >= sizeof f->key || strlen(key) != n || !valid_key(key) || !isfinite(f->number))
      luaL_error(L, "invalid state");
    memcpy(f->key, key, n + 1);
    lua_pop(L, 1);
  }
}

static Render *request(lua_State *L) {
  void *context;
  lua_getallocf(L, &context);
  Render *r = context;
  if (++r->queries > 64) luaL_error(L, "query limit");
  return r;
}

static const char *argument(lua_State *L) {
  size_t n;
  const char *s = luaL_checklstring(L, 1, &n);
  if (n > 1024 || memchr(s, 0, n)) luaL_error(L, "invalid query");
  return s;
}

static int note_search(lua_State *L) {
  Render *r = request(L);
  const char *key = argument(L);
  lua_newtable(L);
  for (int i = 0; i < 100; ++i) {
    const char *path = r->lookup(r->context, "search", i, key);
    if (!path) break;
    lua_pushstring(L, path);
    lua_rawseti(L, -2, i+1);
  }
  return 1;
}

static int note_read(lua_State *L) {
  Render *r = request(L);
  const char *body = r->lookup(r->context, "read", 0, argument(L));
  lua_pushstring(L, body);
  return 1;
}

static int list_tasks(lua_State *L) {
  Render *r = request(L);
  lua_newtable(L);
  const char *fields[] = {"title", "project", "start", "due", "reminder", "done"};
  for (int i = 0; i < 500; ++i) {
    if (!r->lookup(r->context, "title", i, "")) break;
    lua_newtable(L);
    lua_pushinteger(L, i+1);
    lua_setfield(L, -2, "id");
    for (size_t j = 0; j < sizeof fields / sizeof *fields; ++j) {
      const char *s = r->lookup(r->context, fields[j], i, "");
      if (!s) continue;
      if (!strcmp(fields[j], "done")) lua_pushboolean(L, *s == '1');
      else lua_pushstring(L, s);
      lua_setfield(L, -2, fields[j]);
    }
    lua_rawseti(L, -2, i+1);
  }
  return 1;
}

static int calendar_day(lua_State *L) {
  Render *r = request(L);
  const char *key = argument(L);
  lua_newtable(L);
  const char *count = r->lookup(r->context, "count", 0, key);
  lua_pushinteger(L, count ? atoi(count) : 0);
  lua_setfield(L, -2, "count");
  lua_pushboolean(L, r->lookup(r->context, "daily", 0, key) != NULL);
  lua_setfield(L, -2, "daily");
  return 1;
}

static void read_action(lua_State *L, Render *r) {
  lua_getfield(L, -1, "action");
  if (!lua_isnil(L, -1)) {
    if (!*r->event) luaL_error(L, "action requires user event");
    luaL_checktype(L, -1, LUA_TTABLE);
    WidgetAction *a = r->action;
    field(L, "kind", a->kind, sizeof a->kind);
    if (!*a->kind) luaL_error(L, "empty action");
    field(L, "target", a->target, sizeof a->target);
    field(L, "text", a->text, sizeof a->text);
  }
  lua_pop(L, 1);
}

static int render(lua_State *L) {
  Render *r = lua_touserdata(L, 1);
  luaL_requiref(L, "math", luaopen_math, 1);
  lua_pop(L, 1);
  lua_newtable(L);
  lua_pushcfunction(L, widget); lua_setfield(L, -2, "panel");
  lua_pushstring(L, r->event); lua_setfield(L, -2, "event");
  lua_newtable(L);
  for (int i = 0; i < MAX_FIELDS && r->state[i].key[0]; ++i) {
    lua_pushnumber(L, r->state[i].number);
    lua_setfield(L, -2, r->state[i].key);
  }
  lua_pushvalue(L, -1);
  lua_setfield(L, -3, "state");
  lua_insert(L, -2); // Keep the original state table below the script result.
  lua_pushcfunction(L, widget); lua_setfield(L, -2, "widget");
  lua_pushstring(L, r->date); lua_setfield(L, -2, "date");
  lua_pushinteger(L, 3); lua_setfield(L, -2, "api");
  const char *permissions[] = {"notes.read", "notes.write", "tasks.read", "tasks.write", "calendar.read"};
  lua_newtable(L);
  for (size_t i = 0; i < sizeof permissions / sizeof *permissions; ++i) {
    lua_pushboolean(L, r->lookup(r->context, permissions[i], 0, "") != NULL);
    lua_setfield(L, -2, permissions[i]);
  }
  lua_setfield(L, -2, "access");
  if (r->lookup(r->context, "notes.read", 0, "")) {
    lua_newtable(L);
    lua_pushcfunction(L, note_search); lua_setfield(L, -2, "search");
    lua_pushcfunction(L, note_read); lua_setfield(L, -2, "read");
    lua_setfield(L, -2, "notes");
  }
  if (r->lookup(r->context, "calendar.read", 0, "")) {
    lua_newtable(L);
    lua_pushcfunction(L, calendar_day); lua_setfield(L, -2, "on");
    lua_setfield(L, -2, "calendar");
  }
  lua_newtable(L);
  if (r->lookup(r->context, "tasks.read", 0, "")) {
    lua_pushcfunction(L, list_tasks); lua_setfield(L, -2, "list");
  }
  lua_pushinteger(L, r->done); lua_setfield(L, -2, "done");
  lua_pushinteger(L, r->total); lua_setfield(L, -2, "total");
  lua_setfield(L, -2, "tasks");
  lua_setglobal(L, "memento");
  if (luaL_loadbufferx(L,r->source,strlen(r->source),"widget","t")) return lua_error(L);
  lua_sethook(L,stop,LUA_MASKCOUNT,100000);
  lua_call(L,0,1);
  luaL_checktype(L,-1,LUA_TTABLE);
  field(L,"title",r->title,512);
  field(L,"detail",r->detail,2048);
  read_controls(L, r->controls);
  read_action(L, r);
  char kind[16];
  field(L,"kind",kind,sizeof(kind));
  if (strcmp(kind,"progress")==0) {
    lua_getfield(L,-1,"value");
    double n = luaL_checknumber(L,-1);
    if (!isfinite(n) || n<0 || n>1) return luaL_error(L,"invalid progress");
    *r->value=n;
    lua_pop(L, 1);
  } else if (strcmp(kind,"text")!=0) return luaL_error(L,"unknown widget");
  lua_pop(L, 1);
  read_state(L, r->state);
  return 0;
}

int validate_widget(const char *source) {
  Render r = {0};
  if (strlen(source)>64000) return 0;
  lua_State *L = lua_newstate(limited,&r,luaL_makeseed(NULL));
  if (!L) return 0;
  int valid = luaL_loadbufferx(L,source,strlen(source),"widget","t")==LUA_OK;
  lua_close(L);
  return valid;
}

int render_widget(const char *source, const char *date, int done, int total,
                  char *title, char *detail, double *value, const char *event,
                  WidgetField *state, WidgetControl *controls,
                  void *context, WidgetLookup lookup, WidgetAction *action) {
  if (strlen(source)>64000) return 0;
  Render r = {source,date,done,total,title,detail,value,event,state,controls,context,lookup,action,0,0};
  *value=-1; *title=*detail=0;
  lua_State *L = lua_newstate(limited,&r,luaL_makeseed(NULL));
  if (!L) return 0;
  lua_pushcfunction(L,render);
  lua_pushlightuserdata(L,&r);
  int ok = lua_pcall(L,1,0,0)==LUA_OK && *title;
  lua_close(L);
  return ok;
}
