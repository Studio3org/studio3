/// Simple id + label option for create-post pickers.
class PostPickerOption {
  const PostPickerOption({
    required this.id,
    required this.name,
  });

  final String id;
  final String name;
}

abstract final class EventCategoryOptions {
  EventCategoryOptions._();

  /// Every category the server accepts (`EVENT_CATEGORIES`), in sentence case as the hosting
  /// boards write them (`HostDetails` "Gallery walk").
  static const all = <PostPickerOption>[
    PostPickerOption(id: 'gallery_walk', name: 'Gallery walk'),
    PostPickerOption(id: 'exhibition', name: 'Exhibition'),
    PostPickerOption(id: 'workshop', name: 'Workshop'),
    PostPickerOption(id: 'talks_panels', name: 'Talks and panels'),
    PostPickerOption(id: 'demos_performances', name: 'Demos and performances'),
    PostPickerOption(id: 'studio_visit', name: 'Studio visit'),
    PostPickerOption(id: 'popup', name: 'Pop-up'),
    PostPickerOption(id: 'market', name: 'Market'),
    PostPickerOption(id: 'auction', name: 'Auction'),
    PostPickerOption(id: 'other', name: 'Other'),
  ];

  static PostPickerOption? byId(String id) {
    for (final option in all) {
      if (option.id == id) return option;
    }
    return null;
  }
}
