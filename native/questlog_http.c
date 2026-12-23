/* Several HTTP requests at the same time, through libcurl. Only the status of each answer counts. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <curl/curl.h>

#include <caml/alloc.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/signals.h>

enum { FAILED = 0, TIMED_OUT = -1 };

typedef struct {
  CURL *curl;
  struct curl_slist *headers;
  long status; /* or one of the above */
} exchange;

static pthread_once_t once = PTHREAD_ONCE_INIT;
static void prepare(void) { curl_global_init(CURL_GLOBAL_DEFAULT); }

/* The answer is known with the end of its headers; what follows them need not arrive. */
static size_t read_header(char *line, size_t one, size_t length, void *state) {
  exchange *current = state;
  (void)one;
  if (length <= 2 && (line[0] == '\r' || line[0] == '\n')) {
    long status = 0;
    curl_easy_getinfo(current->curl, CURLINFO_RESPONSE_CODE, &status);
    if (status >= 200) {
      current->status = status;
      return 0;
    }
  }
  return length;
}

static size_t ignore(char *part, size_t one, size_t length, void *state) {
  (void)part, (void)one, (void)state;
  return length;
}

/* Where Linux distributions keep the certificates that a static build cannot know about. */
static const char *certificates(void) {
  const char *given = getenv("SSL_CERT_FILE");
  if (given != NULL && *given) return given;
#ifndef __APPLE__
  static const char *const places[] = {
      "/etc/ssl/certs/ca-certificates.crt", "/etc/pki/tls/certs/ca-bundle.crt",
      "/etc/ssl/ca-bundle.pem", "/etc/ssl/cert.pem", NULL};
  for (int i = 0; places[i] != NULL; i++) {
    FILE *file = fopen(places[i], "r");
    if (file != NULL) {
      fclose(file);
      return places[i];
    }
  }
#endif
  return NULL;
}

static void perform(CURLM *multi, exchange *exchanges, mlsize_t count) {
  int running = 0, left;
  do {
    if (curl_multi_perform(multi, &running) != CURLM_OK) break;
    for (CURLMsg *message; (message = curl_multi_info_read(multi, &left)) != NULL;) {
      if (message->msg != CURLMSG_DONE) continue;
      for (mlsize_t i = 0; i < count; i++)
        if (exchanges[i].curl == message->easy_handle && exchanges[i].status == FAILED &&
            message->data.result == CURLE_OPERATION_TIMEDOUT)
          exchanges[i].status = TIMED_OUT;
    }
  } while (running > 0 && curl_multi_wait(multi, NULL, 0, 1000, NULL) == CURLM_OK);
}

/* requests: an array of (url, headers, body). */
value questlog_post_all(value requests, value milliseconds) {
  CAMLparam1(requests);
  CAMLlocal1(result);
  mlsize_t count = Wosize_val(requests);
  long timeout = Long_val(milliseconds);
  exchange *exchanges = calloc(count + 1, sizeof *exchanges);
  const char *authorities = certificates();
  pthread_once(&once, prepare);
  CURLM *multi = curl_multi_init();
  if (exchanges == NULL || multi == NULL) caml_raise_out_of_memory();
  for (mlsize_t i = 0; i < count; i++) {
    value request = Field(requests, i), headers = Field(request, 1), body = Field(request, 2);
    exchange *current = &exchanges[i];
    CURL *curl = current->curl = curl_easy_init();
    if (curl == NULL) continue;
    for (mlsize_t at = 0; at < Wosize_val(headers); at++)
      current->headers = curl_slist_append(current->headers, String_val(Field(headers, at)));
    curl_easy_setopt(curl, CURLOPT_URL, String_val(Field(request, 0)));
    curl_easy_setopt(curl, CURLOPT_HTTPHEADER, current->headers);
    curl_easy_setopt(curl, CURLOPT_POSTFIELDSIZE_LARGE, (curl_off_t)caml_string_length(body));
    curl_easy_setopt(curl, CURLOPT_COPYPOSTFIELDS, String_val(body));
    curl_easy_setopt(curl, CURLOPT_HTTP_VERSION, (long)CURL_HTTP_VERSION_1_1);
    curl_easy_setopt(curl, CURLOPT_PROTOCOLS_STR, "http,https");
    curl_easy_setopt(curl, CURLOPT_PROXY, "");
    curl_easy_setopt(curl, CURLOPT_TIMEOUT_MS, timeout);
    curl_easy_setopt(curl, CURLOPT_NOSIGNAL, 1L);
    if (authorities != NULL) curl_easy_setopt(curl, CURLOPT_CAINFO, authorities);
    curl_easy_setopt(curl, CURLOPT_HEADERFUNCTION, read_header);
    curl_easy_setopt(curl, CURLOPT_HEADERDATA, current);
    curl_easy_setopt(curl, CURLOPT_WRITEFUNCTION, ignore);
    curl_multi_add_handle(multi, curl);
  }
  caml_enter_blocking_section_no_pending();
  perform(multi, exchanges, count);
  for (mlsize_t i = 0; i < count; i++) {
    if (exchanges[i].curl == NULL) continue;
    curl_multi_remove_handle(multi, exchanges[i].curl);
    curl_easy_cleanup(exchanges[i].curl);
    curl_slist_free_all(exchanges[i].headers);
  }
  curl_multi_cleanup(multi);
  caml_leave_blocking_section();
  result = caml_alloc(count, 0);
  for (mlsize_t i = 0; i < count; i++) Store_field(result, i, Val_long(exchanges[i].status));
  free(exchanges);
  CAMLreturn(result);
}
