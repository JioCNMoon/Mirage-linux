/* Minimal stdin/stdout JSON-RPC client for the Mirage companion core.
 * Each stdin line: {"method":"...","params":{...}}
 * Each stdout line: [cb] <json>  (from mab_callback)
 */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <stdint.h>
#include <string.h>
#include <time.h>
typedef void (*cb_t)(const char*, void*);
extern void mab_init(cb_t cb, void *ctx);
extern uint64_t mab_call(const char *method, const char *params);
static void on_msg(const char *json, void *ctx){
  printf("[cb] %s\n", json); fflush(stdout);
}
int main(void){
  mab_init(on_msg, NULL);
  char *line = NULL; size_t cap = 0;
  while (getline(&line, &cap, stdin) > 0) {
    /* crude JSON string extraction for "method" and "params" */
    char *m = strstr(line, "\"method\"");
    char *p = strstr(line, "\"params\"");
    if (!m) continue;
    m = strchr(m, ':'); if (!m) continue; m++;
    while (*m == ' ' || *m == '\t') m++;
    if (*m != '"') continue;
    m++;
    char method[128]; size_t n = 0;
    while (*m && *m != '"' && n < sizeof(method)-1) method[n++] = *m++;
    method[n] = 0;
    char params[65536] = "{}";
    if (p) {
      p = strchr(p, ':'); if (p) {
        p++; while (*p == ' ' || *p == '\t') p++;
        /* take balanced JSON object */
        int depth = 0; size_t k = 0; int in_str = 0, esc = 0;
        for (; *p && k < sizeof(params)-1; p++) {
          char c = *p;
          if (in_str) {
            params[k++] = c;
            if (esc) esc = 0; else if (c == '\\') esc = 1; else if (c == '"') in_str = 0;
            continue;
          }
          if (c == '"') { in_str = 1; params[k++] = c; continue; }
          if (c == '{' || c == '[') depth++;
          if (c == '}' || c == ']') { depth--; params[k++] = c; if (depth == 0) break; continue; }
          if (depth > 0) params[k++] = c;
        }
        params[k] = 0;
        if (depth != 0) strcpy(params, "{}");
      }
    }
    uint64_t id = mab_call(method, params);
    printf("[call] %s -> id=%llu\n", method, (unsigned long long)id); fflush(stdout);
  }
  return 0;
}
