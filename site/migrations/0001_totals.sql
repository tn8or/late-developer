-- Weekly totals of the anonymous statistics. Single reports are never stored.
-- week is the Monday of the week a report arrived in.
CREATE TABLE reports (
  week TEXT NOT NULL,
  platform TEXT NOT NULL,
  app TEXT NOT NULL,
  count INTEGER NOT NULL,
  PRIMARY KEY (week, platform, app)
) WITHOUT ROWID;

CREATE TABLE edits (
  week TEXT NOT NULL,
  platform TEXT NOT NULL,
  app TEXT NOT NULL,
  style TEXT NOT NULL,
  light TEXT NOT NULL,
  colour TEXT NOT NULL,
  crop TEXT NOT NULL,
  series INTEGER NOT NULL,
  kept INTEGER NOT NULL,
  count INTEGER NOT NULL,
  PRIMARY KEY (week, platform, app, style, light, colour, crop, series, kept)
) WITHOUT ROWID;
