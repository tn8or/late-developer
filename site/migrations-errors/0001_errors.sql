-- Errors that people have sent from the app, one by one. day is the day it arrived, in UTC.
-- The Worker deletes them after 90 days, as the privacy policy says.
CREATE TABLE errors (
  id INTEGER PRIMARY KEY,
  day TEXT NOT NULL,
  platform TEXT NOT NULL,
  model TEXT NOT NULL,
  system TEXT NOT NULL,
  app TEXT NOT NULL,
  build TEXT NOT NULL,
  text TEXT NOT NULL
);

CREATE INDEX errors_by_day ON errors (day);
