/// The whole list: a genre outside it is dropped on decode, and a change to it changes `Fixtures/catalog-contract/genres-v1.json` and the publisher with it.
public enum NovelGenre: String, Codable, CaseIterable, Sendable {
  case action = "Action"
  case adventure = "Adventure"
  case comedy = "Comedy"
  case drama = "Drama"
  case easternFantasy = "Eastern Fantasy"
  case fantasy = "Fantasy"
  case historical = "Historical"
  case horror = "Horror"
  case mystery = "Mystery"
  case psychological = "Psychological"
  case romance = "Romance"
  case sciFi = "Sci-fi"
  case sliceOfLife = "Slice of Life"
  case sports = "Sports"
  case supernatural = "Supernatural"
  case tragedy = "Tragedy"
}
