-- One row for each summary, with no time and nothing about who sent it.
CREATE TABLE IF NOT EXISTS shapes (
  platform TEXT NOT NULL,
  app TEXT NOT NULL,
  facts TEXT NOT NULL,
  counts TEXT NOT NULL
);
