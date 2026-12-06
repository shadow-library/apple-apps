export type CatalogErrorCode =
  | 'usage'
  | 'source.missing'
  | 'source.invalid'
  | 'source.invalid_id'
  | 'source.duplicate'
  | 'source.invalid_text'
  | 'source.invalid_chapter'
  | 'source.invalid_image'
  | 'source.too_large'
  | 'publish.invalid_tree'
  | 'publish.unsafe_location'
  | 'publish.invalid_previous'
  | 'publish.io'
  | 'check.violations';

export class CatalogToolError extends Error {
  constructor(
    readonly code: CatalogErrorCode,
    message: string
  ) {
    super(message);
    this.name = 'CatalogToolError';
  }
}
