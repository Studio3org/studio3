/**
 * Shared selection option definitions matching Flutter app data sources:
 * - lib/data/post_picker_options.dart
 * - lib/data/post_location_options.dart
 */

// Medium, style and materials come from the server (services/catalogApi.js), not from here.

export const LOCATION_OPTIONS = [
  { id: 'nyc', name: 'New York, NY, USA' },
  { id: 'london', name: 'London, United Kingdom' },
  { id: 'paris', name: 'Paris, France' },
  { id: 'tokyo', name: 'Tokyo, Japan' },
  { id: 'berlin', name: 'Berlin, Germany' },
  { id: 'la', name: 'Los Angeles, CA, USA' },
  { id: 'sf', name: 'San Francisco, CA, USA' },
  { id: 'milan', name: 'Milan, Italy' },
];

/** lib/data/post_picker_options.dart's EventCategoryOptions. */
export const EVENT_CATEGORY_OPTIONS = [
  { id: 'workshop', name: 'Workshop' },
  { id: 'gallery_walk', name: 'Gallery Walk' },
  { id: 'exhibition', name: 'Exhibition' },
  { id: 'talks_panels', name: 'Talks & Panels' },
  { id: 'demos_performances', name: 'Demos & Performances' },
];
