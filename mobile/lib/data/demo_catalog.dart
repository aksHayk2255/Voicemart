import '../models/product.dart';
import '../models/shopping_plan.dart';

/// Local Phase 2 demonstration product catalog (24 products across 5 categories).
///
/// Clearly separated from live backend inventory so users and developers can
/// distinguish local demonstration data from Phase 3 backend search results.
class DemoCatalog {
  DemoCatalog._();

  static const List<String> categories = [
    'Furniture',
    'Electronics',
    'Home appliances',
    'Lighting',
    'Accessories',
  ];

  static const List<Product> products = [
    // --- FURNITURE (5) ---
    Product(
      id: 'furn-chair-01',
      name: 'ComfortMesh Ergonomic Study Chair',
      category: 'Furniture',
      description:
          'Breathable mesh-back study chair with lumbar support, pneumatic height lift, and smooth-roll casters.',
      priceInr: 3200,
      rating: 4.6,
      imageKey: 'chair_mesh',
      isFeatured: true,
      isRecommended: true,
      specifications: {
        'Material': 'Breathable Mesh & Steel Base',
        'Weight Capacity': '110 kg',
        'Seat Height': '44–54 cm adjustable',
        'Warranty': '2 Years',
      },
      features: [
        'Tactile height lever easy to locate by touch',
        'Contoured lumbar cushion for long desk sessions',
        'Anti-slip 5-star caster base',
      ],
    ),
    Product(
      id: 'furn-table-01',
      name: 'OakCraft Solid Wood Study Table',
      category: 'Furniture',
      description:
          'Sturdy engineered-oak work desk with rounded safety corners and built-in cable grommet.',
      priceInr: 4800,
      rating: 4.7,
      imageKey: 'table_wood',
      isFeatured: true,
      isRecommended: true,
      specifications: {
        'Dimensions': '120 x 60 x 75 cm',
        'Finish': 'Matte Natural Oak',
        'Frame': 'Powder-Coated Steel',
        'Assembly': '15-minute tool-free bolt lock',
      },
      features: [
        'Smooth rounded edges for bump-free navigation',
        'Spacious top fits laptop, lamp, and tactile organizer',
        'Scratch-resistant matte laminate surface',
      ],
    ),
    Product(
      id: 'furn-chair-02',
      name: 'Nordic Cushioned Accent Chair',
      category: 'Furniture',
      description:
          'Padded linen lounge chair with solid beechwood legs suitable for reading corners.',
      priceInr: 4200,
      rating: 4.5,
      imageKey: 'chair_accent',
      specifications: {
        'Upholstery': 'Woven Cotton Linen',
        'Legs': 'Solid Beechwood',
        'Width': '64 cm',
        'Warranty': '1 Year',
      },
      features: [
        'High-density foam seat cushion',
        'Wide supportive armrests',
        'Felt floor protectors included',
      ],
    ),
    Product(
      id: 'furn-table-02',
      name: 'FlexiFold Compact Laptop Desk',
      category: 'Furniture',
      description:
          'Space-saving folding study table that opens in seconds and stores flat behind a door.',
      priceInr: 2650,
      rating: 4.3,
      imageKey: 'table_fold',
      specifications: {
        'Dimensions': '90 x 50 x 73 cm',
        'Weight': '8.2 kg',
        'Folded Thickness': '7 cm',
        'Frame': 'Steel X-Brace',
      },
      features: [
        'Zero assembly required out of the box',
        'Locking side latches with tactile click',
        'Ideal for compact apartments',
      ],
    ),
    Product(
      id: 'furn-shelf-01',
      name: 'TimberTier 4-Shelf Bookcase',
      category: 'Furniture',
      description:
          'Open 4-tier storage organizer with raised side rails so items stay neatly aligned.',
      priceInr: 3450,
      rating: 4.4,
      imageKey: 'shelf_4tier',
      specifications: {
        'Dimensions': '60 x 30 x 122 cm',
        'Shelf Load': '15 kg per tier',
        'Material': 'Engineered Wood',
        'Color': 'Warm Walnut',
      },
      features: [
        'Raised side guards prevent books from slipping',
        'Evenly spaced shelf heights',
        'Includes wall-anchor safety kit',
      ],
    ),

    // --- LIGHTING (5) ---
    Product(
      id: 'light-lamp-01',
      name: 'LumiTouch Warm LED Desk Lamp',
      category: 'Lighting',
      description:
          'Glare-free LED study lamp with a large raised tactile power button and flexible gooseneck.',
      priceInr: 1500,
      rating: 4.8,
      imageKey: 'lamp_desk',
      isFeatured: true,
      isRecommended: true,
      specifications: {
        'Brightness': '600 Lumens (3 levels)',
        'Color Temp': '3000K–5000K',
        'Power': 'USB-C / AC Adapter (10W)',
        'Controls': 'Raised Tactile Base Button',
      },
      features: [
        'Distinct audible click on brightness toggle',
        'Weighted non-tip base',
        'Flicker-free eye comfort diffuser',
      ],
    ),
    Product(
      id: 'light-lamp-02',
      name: 'AuraVoice Smart Ambient Floor Lamp',
      category: 'Lighting',
      description:
          'Standing corner floor lamp compatible with voice assistants and physical foot switch.',
      priceInr: 2499,
      rating: 4.5,
      imageKey: 'lamp_floor',
      specifications: {
        'Height': '145 cm',
        'Connectivity': 'Wi-Fi 2.4 GHz + Foot Switch',
        'Output': '1100 Lumens Warm/Cool',
        'Finish': 'Brushed Charcoal',
      },
      features: [
        'Works with voice commands and tactile foot pedal',
        'Soft linen shade reduces harsh glare',
        'Heavy cast-iron base',
      ],
    ),
    Product(
      id: 'light-lamp-03',
      name: 'GlowTap Bedside Touch Lamp',
      category: 'Lighting',
      description:
          '360-degree touch-activated nightstand lamp with warm amber sleep mode.',
      priceInr: 999,
      rating: 4.4,
      imageKey: 'lamp_bedside',
      specifications: {
        'Battery': '2000 mAh Rechargeable',
        'Runtime': 'Up to 18 hours',
        'Charging': 'USB Type-C',
        'Modes': 'Low, Medium, High, Amber',
      },
      features: [
        'Tap anywhere on top metal ring to turn on',
        'Cordless portability during power cuts',
        'Soft silicone base grip',
      ],
    ),
    Product(
      id: 'light-night-01',
      name: 'SafeStep Motion Hallway Light (Set of 2)',
      category: 'Lighting',
      description:
          'Magnetic rechargeable motion-sensor lights for hallways, closets, and stairways.',
      priceInr: 899,
      rating: 4.6,
      imageKey: 'light_motion',
      specifications: {
        'Sensor Range': '3 meters / 120°',
        'Mount': 'Magnetic Peel & Stick',
        'Pack Size': '2 Units',
        'Charging': 'USB-C',
      },
      features: [
        'Auto-activates when motion is detected in the dark',
        'No wiring or drilling needed',
        'Warm 3000K downward glow',
      ],
    ),
    Product(
      id: 'light-ring-01',
      name: 'FocusBeam Clip-On Reading Light',
      category: 'Lighting',
      description:
          'Lightweight clamp LED light for desks, headboards, and portable work setups.',
      priceInr: 699,
      rating: 4.2,
      imageKey: 'light_clip',
      specifications: {
        'Clamp Opening': 'Up to 4.5 cm',
        'Weight': '180 g',
        'Power': 'USB Powered (1.8 m cable)',
        'Brightness': '350 Lumens',
      },
      features: [
        'Silicone-padded clamp protects furniture',
        '360-degree bendable arm',
        'Inline tactile switch',
      ],
    ),

    // --- ELECTRONICS (7) ---
    Product(
      id: 'elec-laptop-01',
      name: 'AeroBook 14 Accessible Student Laptop',
      category: 'Electronics',
      description:
          '14-inch lightweight laptop with tactile keyboard markers, crisp stereo speakers for screen readers, and 10-hour battery.',
      priceInr: 36990,
      rating: 4.6,
      imageKey: 'laptop_student',
      isFeatured: true,
      isRecommended: true,
      specifications: {
        'Processor': 'Intel Core i3 13th Gen',
        'RAM / Storage': '8 GB / 512 GB SSD',
        'Display': '14" Anti-Glare FHD',
        'Audio': 'Dual Front-Firing Speakers',
      },
      features: [
        'Tactile bumps on F, J, and Power keys',
        'Pre-configured keyboard shortcuts for screen readers',
        'Fast USB-C charging',
      ],
    ),
    Product(
      id: 'elec-laptop-02',
      name: 'ValuePad 15 Everyday Laptop',
      category: 'Electronics',
      description:
          'Affordable 15.6-inch everyday laptop with full numpad, matte finish, and dual-mic array for voice commands.',
      priceInr: 28490,
      rating: 4.4,
      imageKey: 'laptop_budget',
      specifications: {
        'Processor': 'AMD Ryzen 3 7320U',
        'RAM / Storage': '8 GB / 256 GB SSD',
        'Display': '15.6" Matte HD',
        'Weight': '1.68 kg',
      },
      features: [
        'Full-size keyboard with dedicated number pad',
        'Dual far-field microphones for voice dictation',
        'Anti-glare matte screen reduces eye strain',
      ],
    ),
    Product(
      id: 'elec-headphone-01',
      name: 'SoundClear Wireless ANC Headphones',
      category: 'Electronics',
      description:
          'Over-ear Bluetooth 5.3 headphones with spoken battery prompts and physical side buttons.',
      priceInr: 3999,
      rating: 4.7,
      imageKey: 'headphones_anc',
      isFeatured: true,
      isRecommended: true,
      specifications: {
        'Driver': '40 mm Dynamic',
        'Battery Life': '45 Hours',
        'Bluetooth': '5.3 Multipoint',
        'Controls': 'Tactile Raised Buttons',
      },
      features: [
        'Spoken voice alerts for power, pairing, and battery %',
        'Active noise cancellation for clearer screen-reader audio',
        'USB-C fast charge: 10 mins gives 5 hours playback',
      ],
    ),
    Product(
      id: 'elec-speaker-01',
      name: 'EchoPulse Smart Voice Speaker',
      category: 'Electronics',
      description:
          'Far-field 4-mic smart speaker with crisp vocal clarity and physical mic-mute button.',
      priceInr: 3499,
      rating: 4.6,
      imageKey: 'speaker_smart',
      isRecommended: true,
      specifications: {
        'Microphones': '4 Far-Field Mics',
        'Audio': '360° Full-Range Driver',
        'Connectivity': 'Dual-Band Wi-Fi + BT 5.0',
        'Privacy': 'Physical Hardware Mic Mute',
      },
      features: [
        'Tactile plus/minus/mute buttons on top ring',
        'High vocal clarity tuned for TTS and podcasts',
        'Compact fabric-wrapped cylinder',
      ],
    ),
    Product(
      id: 'elec-powerbank-01',
      name: 'VoltSafe 20000mAh Fast Power Bank',
      category: 'Electronics',
      description:
          'High-capacity 22.5W USB-C power bank with tactile ridged casing and audio-friendly status.',
      priceInr: 1799,
      rating: 4.5,
      imageKey: 'powerbank_20k',
      specifications: {
        'Capacity': '20,000 mAh',
        'Output': '22.5W PD + Dual USB-A',
        'Weight': '390 g',
        'Protection': 'Overcharge & Surge Safe',
      },
      features: [
        'Textured grip surface prevents slipping',
        'Distinct port shapes for blind plug-in',
        'Airline cabin approved',
      ],
    ),
    Product(
      id: 'elec-keyboard-01',
      name: 'KeySense Tactile Wireless Keyboard',
      category: 'Electronics',
      description:
          'Compact mechanical-feel Bluetooth keyboard with high-contrast legends and tactile F/J bumps.',
      priceInr: 2299,
      rating: 4.5,
      imageKey: 'keyboard_bt',
      specifications: {
        'Layout': '75% Compact QWERTY',
        'Devices': 'Pairs up to 3 devices',
        'Battery': 'Rechargeable (60 days)',
        'Compatibility': 'Android, Windows, macOS',
      },
      features: [
        'Pronounced tactile home-row bumps',
        'Dedicated Android home and voice-input keys',
        'Quiet tactile scissor-mechanical switches',
      ],
    ),
    Product(
      id: 'elec-webcam-01',
      name: 'ClearView 1080p Auto-Focus Webcam',
      category: 'Electronics',
      description:
          'Full HD USB webcam with dual noise-reducing mics and physical sliding privacy shutter.',
      priceInr: 1999,
      rating: 4.3,
      imageKey: 'webcam_hd',
      specifications: {
        'Resolution': '1080p @ 30fps',
        'Microphones': 'Dual Stereo',
        'Privacy': 'Built-in Sliding Cover',
        'Connection': 'USB-A Plug & Play',
      },
      features: [
        'Tactile privacy cover clicks cleanly shut',
        'Universal monitor & tripod mount',
        'Auto low-light balance',
      ],
    ),

    // --- HOME APPLIANCES (5) ---
    Product(
      id: 'appl-scale-01',
      name: 'VoiceWeigh Talking Kitchen Scale',
      category: 'Home appliances',
      description:
          'Digital food scale that speaks exact weights aloud in grams, kilograms, or ounces.',
      priceInr: 1850,
      rating: 4.8,
      imageKey: 'scale_talking',
      isFeatured: true,
      isRecommended: true,
      specifications: {
        'Capacity': '5 kg (1 g precision)',
        'Audio': 'Clear Spoken English Voice',
        'Surface': 'Brushed Stainless Steel',
        'Power': '3x AAA Batteries (included)',
      },
      features: [
        'Announces tare reset and live measurements aloud',
        'Raised tactile buttons for Unit, Tare, and Repeat',
        'Non-slip rubber feet',
      ],
    ),
    Product(
      id: 'appl-kettle-01',
      name: 'BoilSafe Double-Wall Electric Kettle',
      category: 'Home appliances',
      description:
          '1.5L cool-touch stainless steel kettle with auto shut-off and tactile lid-release button.',
      priceInr: 1399,
      rating: 4.6,
      imageKey: 'kettle_electric',
      specifications: {
        'Capacity': '1.5 Liters',
        'Power': '1500W Rapid Boil',
        'Interior': '304 Food-Grade Steel',
        'Safety': 'Boil-Dry Auto Shut-Off',
      },
      features: [
        'Cool-touch outer shell protects hands from burns',
        'Distinct audible click when boiling completes',
        '360-degree cordless swivel base',
      ],
    ),
    Product(
      id: 'appl-purifier-01',
      name: 'PureAir H13 HEPA Room Purifier',
      category: 'Home appliances',
      description:
          'Quiet bedroom air purifier with True HEPA H13 filtration and tactile 3-speed dial.',
      priceInr: 5499,
      rating: 4.7,
      imageKey: 'air_purifier',
      specifications: {
        'Coverage': 'Up to 280 sq. ft.',
        'Filter': '3-Stage True HEPA H13',
        'Noise': '24 dB Sleep Mode',
        'Controls': 'Tactile Rotary Dial',
      },
      features: [
        'Physical detents on dial for Low, Medium, Turbo',
        'Captures 99.97% of dust, pollen, and smoke',
        'Tool-free bottom filter replacement',
      ],
    ),
    Product(
      id: 'appl-cooktop-01',
      name: 'SafeCook Tactile Induction Cooktop',
      category: 'Home appliances',
      description:
          '2000W induction stove with raised tactile push buttons and audible beep confirmations.',
      priceInr: 2899,
      rating: 4.5,
      imageKey: 'induction_cooktop',
      specifications: {
        'Power': '2000W (8 levels)',
        'Surface': 'Micro-Crystal Glass',
        'Controls': 'Raised Tactile Push Buttons',
        'Safety': 'Auto Pan Detection & Timer',
      },
      features: [
        'Physical raised buttons instead of flat touch panels',
        'Distinct audio beep per power step',
        'Auto cool-down fan announcement',
      ],
    ),
    Product(
      id: 'appl-iron-01',
      name: 'GlidePro Ceramic Steam Iron',
      category: 'Home appliances',
      description:
          '1600W ceramic soleplate iron with notched fabric dial and 3-way auto shut-off safety.',
      priceInr: 1649,
      rating: 4.4,
      imageKey: 'steam_iron',
      specifications: {
        'Power': '1600W',
        'Soleplate': 'Non-Stick Ceramic',
        'Tank': '280 ml',
        'Safety': '30s Horizontal Auto Shut-Off',
      },
      features: [
        'Notched temperature dial for easy tactile setting',
        'Automatic motion-based safety shut-off',
        '360-degree swivel cord',
      ],
    ),

    // --- ACCESSORIES (4) ---
    Product(
      id: 'acc-stand-01',
      name: 'AluLift Ergonomic Laptop Stand',
      category: 'Accessories',
      description:
          'Foldable anodized aluminum laptop riser with 6 notched height angles and silicone pads.',
      priceInr: 899,
      rating: 4.6,
      imageKey: 'laptop_stand',
      isRecommended: true,
      specifications: {
        'Material': 'Aluminum Alloy',
        'Height Levels': '6 Notched Angles',
        'Max Load': '10 kg',
        'Weight': '260 g',
      },
      features: [
        'Positive locking notches at each angle',
        'Includes soft travel pouch',
        'Improves posture and cooling airflow',
      ],
    ),
    Product(
      id: 'acc-cable-01',
      name: 'TactileBraided USB-C Cable Pack (2m)',
      category: 'Accessories',
      description:
          'Twin-pack 60W braided USB-C cables with textured ribbed connector heads for easy orientation.',
      priceInr: 499,
      rating: 4.7,
      imageKey: 'cable_usbc',
      specifications: {
        'Length': '2 Meters x 2',
        'Power Rating': '60W USB-PD',
        'Jacket': 'Double-Braided Nylon',
        'Connector': 'Reversible USB-C',
      },
      features: [
        'Ribbed grip collars easy to distinguish by touch',
        '10,000+ bend tested strain relief',
        'Velcro cable ties attached',
      ],
    ),
    Product(
      id: 'acc-mat-01',
      name: 'DeskAnchor Non-Slip Felt & Cork Mat',
      category: 'Accessories',
      description:
          'Large 80x40 cm desk mat with stitched edge border helping define workspace zones by touch.',
      priceInr: 649,
      rating: 4.5,
      imageKey: 'desk_mat',
      specifications: {
        'Dimensions': '80 x 40 cm',
        'Material': 'Merino Felt Top + Cork Base',
        'Thickness': '3 mm',
        'Edge': 'Raised Stitched Border',
      },
      features: [
        'Raised perimeter makes keyboard and mouse zone easy to feel',
        'Non-slip natural cork underside',
        'Warm quiet surface for wrists',
      ],
    ),
    Product(
      id: 'acc-case-01',
      name: 'GripGuard Tactile Android Phone Case',
      category: 'Accessories',
      description:
          'Shock-absorbing matte silicone case with raised lanyard loop and ribbed side grip.',
      priceInr: 549,
      rating: 4.4,
      imageKey: 'phone_case',
      specifications: {
        'Material': 'Matte Liquid Silicone',
        'Drop Rating': '1.8 Meters',
        'Lanyard': 'Wrist Strap Included',
        'Profile': 'Raised Camera & Screen Lip',
      },
      features: [
        'Distinct side button cutouts for effortless tactile press',
        'Anti-drop wrist lanyard included',
        'Microfiber inner lining',
      ],
    ),
  ];

  static Product byId(String id) {
    return products.firstWhere(
      (p) => p.id == id,
      orElse: () => products.first,
    );
  }

  static List<Product> byCategory(String category) {
    return products
        .where((p) => p.category.toLowerCase() == category.toLowerCase())
        .toList();
  }

  static List<Product> search(String query, {String? category}) {
    final q = query.trim().toLowerCase();
    return products.where((p) {
      final matchesCategory = category == null ||
          category.isEmpty ||
          category == 'All' ||
          p.category.toLowerCase() == category.toLowerCase();
      if (!matchesCategory) return false;
      if (q.isEmpty) return true;
      return p.name.toLowerCase().contains(q) ||
          p.category.toLowerCase().contains(q) ||
          p.description.toLowerCase().contains(q);
    }).toList();
  }

  static List<Product> get featured =>
      products.where((p) => p.isFeatured).toList();

  static List<Product> get recommended =>
      products.where((p) => p.isRecommended).toList();

  /// Builds the flagship Phase 2 Shopping Plan demonstration:
  /// "I need a chair, table and lamp under ₹10,000."
  /// Chair: ₹3,200 + Table: ₹4,800 + Lamp: ₹1,500 = Total ₹9,500, Remaining ₹500.
  static ShoppingPlan defaultStudySetupPlan() {
    return ShoppingPlan(
      id: 'demo-plan-study-10k',
      prompt: 'I need a chair, table and lamp under ₹10,000.',
      totalBudget: 10000,
      createdAt: DateTime(2026, 12, 15, 10, 0),
      items: [
        ShoppingPlanItem(
          slotLabel: 'Chair',
          product: byId('furn-chair-01'),
        ),
        ShoppingPlanItem(
          slotLabel: 'Table',
          product: byId('furn-table-01'),
        ),
        ShoppingPlanItem(
          slotLabel: 'Lamp',
          product: byId('light-lamp-01'),
        ),
      ],
    );
  }
}
