/* Several HTTP requests at the same time, through libcurl. Only the status of each answer counts. */
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <curl/curl.h>

#include <caml/callback.h>
#include <caml/fail.h>
#include <caml/memory.h>
#include <caml/mlvalues.h>
#include <caml/signals.h>

enum { FAILED = 0, TIMED_OUT = -1 };

typedef struct {
  CURL *curl;
  struct curl_slist *headers;
  long status; /* or one of the above */
  int is_told;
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

/* Carries on until another exchange is over; answers its index, or [count] when none is left. */
static mlsize_t next_done(CURLM *multi, exchange *exchanges, mlsize_t count) {
  int running, left;
  for (;;) {
    CURLMcode code = curl_multi_perform(multi, &running);
    for (CURLMsg *message; (message = curl_multi_info_read(multi, &left)) != NULL;) {
      if (message->msg != CURLMSG_DONE) continue;
      for (mlsize_t i = 0; i < count; i++)
        if (exchanges[i].curl == message->easy_handle) {
          if (exchanges[i].status == FAILED && message->data.result == CURLE_OPERATION_TIMEDOUT)
            exchanges[i].status = TIMED_OUT;
          return i;
        }
    }
    if (code != CURLM_OK || running == 0 ||
        curl_multi_wait(multi, NULL, 0, 1000, NULL) != CURLM_OK)
      return count;
  }
}

/* Answers 0 if [arrived] raised. What it returned then is no value that a root may hold. */
static int tell(value arrived, mlsize_t index, long status, value *failure) {
  value answer = caml_callback2_exn(arrived, Val_long(index), Val_long(status));
  if (!Is_exception_result(answer)) return 1;
  *failure = Extract_exception(answer);
  return 0;
}

/* requests: an array of (url, headers, body). Calls [arrived] with the index and the status of
   each as soon as it is over. */
value questlog_post_all(value requests, value milliseconds, value arrived) {
  CAMLparam2(requests, arrived);
  CAMLlocal1(failure);
  int failed = 0;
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
  for (mlsize_t done = 0; done < count && !failed;) {
    caml_enter_blocking_section_no_pending();
    done = next_done(multi, exchanges, count);
    caml_leave_blocking_section();
    if (done == count) break;
    exchanges[done].is_told = 1;
    failed = !tell(arrived, done, exchanges[done].status, &failure);
  }
  for (mlsize_t i = 0; i < count && !failed; i++)
    if (!exchanges[i].is_told)
      failed = !tell(arrived, i, exchanges[i].status, &failure);
  caml_enter_blocking_section_no_pending();
  for (mlsize_t i = 0; i < count; i++) {
    if (exchanges[i].curl == NULL) continue;
    curl_multi_remove_handle(multi, exchanges[i].curl);
    curl_easy_cleanup(exchanges[i].curl);
    curl_slist_free_all(exchanges[i].headers);
  }
  curl_multi_cleanup(multi);
  caml_leave_blocking_section();
  free(exchanges);
  if (failed) caml_raise(failure);
  CAMLreturn(Val_unit);
}
