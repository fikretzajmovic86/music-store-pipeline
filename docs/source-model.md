# Source model: Chinook 1.4.5 (schema `raw`)

Source: `data/Chinook_Sqlite.sqlite`, loaded with `scripts/load_chinook.sql`.
Playlist and PlaylistTrack are not loaded (the plan does not use them).
Profiled with `SUMMARIZE raw.<table>` on 17 Dec 2026.

## Overview

| Table | Grain (one row is...) | PK | Row count | Expected | Match |
| --- | --- | --- | ---: | ---: | --- |
| Album | one album | AlbumId | 347 | 347 | ✓ |
| Artist | one artist (performer) | ArtistId | 275 | 275 | ✓ |
| Customer | one customer | CustomerId | 59 | 59 | ✓ |
| Employee | one employee | EmployeeId | 8 | 8 | ✓ |
| Genre | one genre | GenreId | 25 | 25 | ✓ |
| Invoice | one invoice | InvoiceId | 412 | 412 | ✓ |
| InvoiceLine | one track sold on one invoice | InvoiceLineId | 2,240 | 2,240 | ✓ |
| MediaType | one media type | MediaTypeId | 5 | 5 | ✓ |
| Track | one track | TrackId | 3,503 | 3,503 | ✓ |

Expected counts: P1 expected results, question 1.
PK uniqueness checked with `COUNT(*)` vs `COUNT(DISTINCT <pk>)`: InvoiceLine 2,240 / 2,240.

## Table details

### Album
- Foreign keys: ArtistId → Artist.ArtistId
- Nulls in key columns: none
- Date range: no date columns

### Artist
- Foreign keys: none
- Nulls in key columns: none
- Date range: no date columns

### Customer
- Foreign keys: SupportRepId → Employee.EmployeeId (the support agent is an employee)
- Nulls in key columns: none in IDs, names, Country, Email
- Nulls in other columns: Company 83.05 %, Fax 79.66 %, State 49.15 %, PostalCode 6.78 %, Phone 1.69 %
- Date range: no date columns
- Notes: SupportRepId values are between 3 and 5

### Employee
- Foreign keys: ReportsTo → Employee.EmployeeId (self-reference: the manager is also an employee)
- Nulls in key columns: ReportsTo 12.50 % (1 of 8 rows: the employee at the top has no manager)
- Date range: BirthDate 1947-09-19 to 1973-08-29, HireDate 2002-04-01 to 2004-03-04
- Notes: all 8 employees are in Alberta, Canada

### Genre
- Foreign keys: none
- Nulls in key columns: none
- Date range: no date columns

### Invoice
- Foreign keys: CustomerId → Customer.CustomerId
- Nulls in key columns: none
- Nulls in other columns: BillingState 49.03 %, BillingPostalCode 6.80 %
- Date range: InvoiceDate 2009-01-01 to 2013-12-22
- Notes: `Total` is DOUBLE (0.99 to 25.86). Invoice has its own Billing* address columns,
  separate from Customer.

### InvoiceLine
- Foreign keys: InvoiceId → Invoice.InvoiceId, TrackId → Track.TrackId
- Nulls in key columns: none
- Date range: no date columns
- Notes: `UnitPrice` is DOUBLE with only two values, 0.99 and 1.99. `Quantity` is always 1.

### MediaType
- Foreign keys: none
- Nulls in key columns: none
- Date range: no date columns

### Track
- Foreign keys: AlbumId → Album.AlbumId, MediaTypeId → MediaType.MediaTypeId,
  GenreId → Genre.GenreId
- Nulls in key columns: none
- Nulls in other columns: Composer 27.92 %
- Date range: no date columns
- Notes: `UnitPrice` is DOUBLE (0.99 or 1.99). Some names contain quotes (e.g. `"40"`).

## Relationships

```mermaid
erDiagram
    Artist    ||--o{ Album       : "has"
    Album     ||--o{ Track       : "contains"
    MediaType ||--o{ Track       : "format of"
    Genre     ||--o{ Track       : "genre of"
    Invoice   ||--o{ InvoiceLine : "has"
    Track     ||--o{ InvoiceLine : "sold as"
    Customer  ||--o{ Invoice     : "pays"
    Employee  ||--o{ Customer    : "supports"
    Employee  |o--o{ Employee    : "manages"
```

`||--o{` means one to zero or more. `|o--o{` on Employee means an employee has zero or one manager.

## Observations
- Money is stored as DOUBLE (Invoice.Total, InvoiceLine.UnitPrice, Track.UnitPrice).
  Floating point is not exact for money; revisit when casting to decimals in P3.
  Example (Q10): the three UK customers each spent 37.62, but `SUM(Total)` as DOUBLE gives
  37.620000000000005 for two of them and 37.62 for the third, so a ranking sees a winner
  where there is a tie. Summing as `DECIMAL(10,2)` shows the real three-way tie.
- Dates are TIMESTAMP, always with time 00:00:00.
- `approx_unique` in `SUMMARIZE` is an estimate (InvoiceLineId shows 2,273 on 2,240 rows),
  so it cannot prove a primary key. Use `COUNT(*)` vs `COUNT(DISTINCT ...)`.
- Employee is self-referencing (ReportsTo), and Customer points to Employee (SupportRepId),
  so Employee plays two roles: manager and support agent.
- Track names contain quotes and commas; this matters when exporting to CSV in P4.
- Not loaded: PlaylistTrack has a composite primary key (PlaylistId + TrackId), because
  neither column is unique on its own.

# Second source: Spotify Tracks Dataset (`raw.spotify_tracks`)

Source: `data/raw/spotify/dataset.csv` from Hugging Face (`maharshipandya/spotify-tracks-dataset`),
loaded with `scripts/load_spotify.sql`, profiled with `scripts/profile_spotify.sql` on 23 Dec 2026.

| Check | Result |
| --- | --- |
| Rows / distinct `track_id` / genres | 114,000 / 89,741 / 114 (1,000 rows per genre) |
| Grain | one track listed under one genre, plus 450 exact copies (113,550 distinct track + genre) |
| Key | none in the file; `column00` is only the row index of the export |
| Differs inside one `track_id` | `track_genre` (16,299 ids) and `popularity` (720 ids), nothing else |
| Nulls | one row (`column00` 65900) has no artist, album and track name |
| Several artists | `artists` holds a list separated by `;`: 30,075 rows, 22,586 tracks |

- No shared ID with Chinook: tracks can only be matched by track name and artist name.
- The same song can have several `track_id`s (single, album, compilation).
- Chinook is not unique by name either: 3,503 tracks, 3,345 distinct track + artist names.
