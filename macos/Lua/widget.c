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
  if (!(lua_isnil(L, -1) && strcmp(key,"detail")==0)) {
    size_t n;
    const char *s = luaL_checklstring(L, -1, &n);
    if (n >= cap || memchr(s, 0, n)) luaL_error(L, "invalid field");
    memcpy(out, s, n+1);
  }
  lua_pop(L, 1);
}

static int render(lua_State *L) {
  Render *r = lua_touserdata(L, 1);
  luaL_requiref(L, "math", luaopen_math, 1);
  lua_pop(L, 1);
  lua_newtable(L);
  lua_pushcfunction(L, widget); lua_setfield(L, -2, "widget");
  lua_pushstring(L, r->date); lua_setfield(L, -2, "date");
  lua_pushinteger(L, 1); lua_setfield(L, -2, "api");
  lua_newtable(L);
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
  char kind[16];
  field(L,"kind",kind,sizeof(kind));
  if (strcmp(kind,"progress")==0) {
    lua_getfield(L,-1,"value");
    double n = luaL_checknumber(L,-1);
    if (!isfinite(n) || n<0 || n>1) return luaL_error(L,"invalid progress");
    *r->value=n;
  } else if (strcmp(kind,"text")!=0) return luaL_error(L,"unknown widget");
  return 0;
}

int render_widget(const char *source, const char *date, int done, int total,
                  char *title, char *detail, double *value) {
  if (strlen(source)>64000) return 0;
  Render r = {source,date,done,total,title,detail,value,0};
  *value=-1; *title=*detail=0;
  lua_State *L = lua_newstate(limited,&r,luaL_makeseed(NULL));
  if (!L) return 0;
  lua_pushcfunction(L,render);
  lua_pushlightuserdata(L,&r);
  int ok = lua_pcall(L,1,0,0)==LUA_OK && *title;
  lua_close(L);
  return ok;
}
