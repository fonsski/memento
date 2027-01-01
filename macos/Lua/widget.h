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

int render_widget(const char *source, const char *date, int done, int total,
                  char *title, char *detail, double *value, const char *event,
                  WidgetField *state, WidgetControl *controls);

#endif
