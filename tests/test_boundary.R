source("src/load.R")
stopifnot(identical(decode('{"items":[1,2]}'), list(items = list(1L, 2L))),
          inherits(try(decode("tests/fixtures/culture.json"), silent = TRUE), "try-error"))
settings <- list(hosts = "127.0.0.1:4317", origins = "http://127.0.0.1:4317")
good <- list(REQUEST_METHOD = "POST", HTTP_HOST = settings$hosts, HTTP_ORIGIN = settings$origins)
ticket <- function(req) ticket_response(req, settings, function() "test-ticket")
stopifnot(ticket(good)$status == 200L)
no_origin <- good
no_origin$HTTP_ORIGIN <- NULL
stopifnot(ticket(no_origin)$status == 403L, ticket(modifyList(good, list(HTTP_ORIGIN = "null")))$status == 403L)
stopifnot(ticket(modifyList(good, list(HTTP_HOST = "untrusted.invalid")))$status == 403L)
stopifnot(ticket(modifyList(good, list(REQUEST_METHOD = "GET")))$status == 405L)

test_live_origins <- function() {
  previous <- Sys.getenv("CULTR_ORIGINS", unset = NA)
  on.exit(if (is.na(previous)) Sys.unsetenv("CULTR_ORIGINS") else Sys.setenv(CULTR_ORIGINS = previous))
  Sys.setenv(CULTR_ORIGINS = "http://Lab:80,https://App:443,http://other:443,https://alt:80")
  live <- authority_settings()
  status <- function(host, origin) {
    req <- list(REQUEST_METHOD = "POST", HTTP_HOST = host, HTTP_ORIGIN = origin)
    ticket_response(req, live, function() "test-ticket")$status
  }
  stopifnot(status("lab", "http://lab") == 200L, status("app", "https://app") == 200L,
            status("other:443", "http://other:443") == 200L, status("alt:80", "https://alt:80") == 200L,
            status("other", "http://other") == 403L, status("alt", "https://alt") == 403L,
            status("app", "http://app") == 403L, status("lab", "https://app") == 403L)

  Sys.setenv(CULTR_ORIGINS = paste("https://app", "http://192.168.1.20:3838",
    "http://localhost:3838", "http://127.0.0.1:3838", "http://[::1]:3838", sep = ","))
  live <- authority_settings()
  for (host in c("192.168.1.20:3838", "localhost:3838", "127.0.0.1:3838", "[::1]:3838")) {
    origin <- paste0("http://", host)
    stopifnot(status(host, origin) == 200L, trusted_request(list(HTTP_HOST = host), live),
              trusted_socket(list(HTTP_HOST = host, HTTP_ORIGIN = origin), live),
              !trusted_request(list(HTTP_HOST = host, HTTP_ORIGIN = "https://app"), live))
  }
  stopifnot(status("[::1]:3839", "http://[::1]:3839") == 403L,
            status("[::1]:3838", "http://localhost:3838") == 403L,
            status("192.168.1.21:3838", "http://192.168.1.21:3838") == 403L)
  Sys.setenv(CULTR_ORIGINS = "http://[::1]:80,https://[::1]:443")
  live <- authority_settings()
  stopifnot(status("[::1]", "http://[::1]") == 200L, status("[::1]", "https://[::1]") == 200L)
}
test_live_origins()

proxy <- list(HTTP_HOST = "127.0.0.1:55501", REMOTE_ADDR = "127.0.0.1", HTTP_SHINY_SHARED_SECRET = "fixture")
stopifnot(trusted_socket(good, settings), trusted_socket(proxy, settings, "55501", "fixture"))
stopifnot(!trusted_socket(proxy, settings, "55502", "fixture"), !trusted_socket(proxy, settings, "55501", "other"))
stopifnot(!trusted_socket(modifyList(proxy, list(HTTP_ORIGIN = "https://untrusted.invalid")), settings, "55501", "fixture"))
db <- open_database(":memory:")
tickets <- browser_tickets(db)
key <- tickets$issue()
stopifnot(!tickets$consume(""), tickets$consume(key), !tickets$consume(key))
DBI::dbDisconnect(db)
cat("PASS: same-origin browser tickets, single use, untrusted requests and private worker hop.\n")
