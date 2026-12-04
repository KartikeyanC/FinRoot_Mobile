/// The reference people asked for: which subcategories are usually a need and
/// which are usually a want. Only a guide to choose by. It changes no figure;
/// the workspace's own choices do (`subcategory_buckets.dart`).
///
/// The same list as the web's `src/lib/needsWantsGuide.ts`: jar → group → subs.
const Map<String, Map<String, List<String>>> kNeedsWantsGuide = {
  'Needs': {
    'Food & Dining': ['Room Cooking / Groceries', 'Nuts & Dry Fruits'],
    'Travel & Transport': ['Commute (Home to Office)', 'Fuel', 'Vehicle Maintenance'],
    'Housing & Utilities': ['Rent', 'Electricity', 'Water', 'Internet', 'Gas', 'Home Maintenance'],
    'Healthcare & Wellness': ['Doctor Consultations', 'Medicines', 'Health Insurance', 'Mental Health'],
    'Shopping & Personal': ['Clothing', 'Footwear', 'Personal Care', 'Grooming'],
    'Debt & Shared Tabs': [
      'Loan EMI',
      'Credit Card Bills',
      'Shared Bills (Friends)',
      'Family Support',
      'Money Owed to Others',
      'Bank Charges',
    ],
  },
  'Play': {
    'Food & Dining': ['Outside Food', 'Snacks', 'Sweets', 'Ice Creams', 'Beverages / Cafe'],
    'Travel & Transport': ['Event/Leisure Travel', 'Temple Visits', 'Hill Stations', 'International Travel'],
    'Entertainment & Leisure': [
      'Streaming Services',
      'Movies / Theater',
      'Gaming',
      'Sports / Gym',
      'Hobbies',
      'Books & Magazines',
    ],
    'Housing & Utilities': ['Furniture'],
    'Healthcare & Wellness': ['Gym / Fitness', 'Wellness / Spa'],
    'Shopping & Personal': ['Accessories', 'Electronics', 'Gadgets'],
    'Social & Celebrations': [
      'Marriage Functions',
      'Birthday Parties',
      'Friend Meetups',
      'Gifts',
      'Festival Celebrations',
    ],
    'Subscriptions & Memberships': [
      'Software / Tools',
      'Cloud Storage',
      'Music / Streaming',
      'News / Publications',
      'Professional Memberships',
      'Club Memberships',
    ],
  },
  'Education': {
    'Education & Development': [
      'Course Fees',
      'Online Courses',
      'Books',
      'Certifications',
      'Workshops',
      'Study Materials',
    ],
  },
  'Giving': {
    'Social & Celebrations': ['Donations'],
  },
};

/// Where the guide puts a subcategory, or null for one it does not know.
String? usualBucket(String group, String sub) {
  for (final e in kNeedsWantsGuide.entries) {
    if (e.value[group]?.contains(sub) ?? false) return e.key;
  }
  return null;
}
