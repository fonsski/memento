#ifndef MEMENTO_WIDGET_H
#define MEMENTO_WIDGET_H

#define MAX_FIELDS 16
#define MAX_CONTROLS 12

typedef struct {
  char key[41];
  double number;
} WidgetField;

typedef struct {
  char id[41], label[256];
  int toggle, active;
} WidgetControl;

typedef const char *(*WidgetLookup)(void *context, const char *field, int index, const char *key);

typedef struct {
  char kind[32], target[1025], text[4097];
} WidgetAction;

static inline const char *widget_action_text(const WidgetAction *action) {
  return action->text;
}

int validate_widget(const char *source);
int render_widget(const char *source, const char *date, int done, int total,
                  char *title, char *detail, double *value, const char *event,
                  WidgetField *state, WidgetControl *controls,
                  void *context, WidgetLookup lookup, WidgetAction *action);

#endif
