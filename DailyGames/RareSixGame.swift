import SwiftUI

// Rare Six — the rare-answer guessing game (Krillion-style), in the
// `rareSix` slot. (Design settled 2026-12-01: Rare Seven was
// removed for good, and Rare Six took over its FORMAT — timed
// prompts against pre-scored rarity banks — with six prompts a
// day instead of seven. The earlier hunt-six-answers design was
// scrapped before it ever shipped.) Six open prompts a day, the
// same six for everyone, 25 seconds per prompt, one typed answer
// each, scored ONLY against the pre-scored bank for that prompt:
// 10 Common, 25 Uncommon, 40 Rare, 60 Deep Cut, 85 Buried,
// 100 One in a Million, 600 max per day. Matching is the suite's
// shared AnswerMatcher (exact/alias first, then core names —
// "Acadia" for "Acadia National Park" — then the guarded fuzzy
// rule). The banks are the audited set (66 prompts x 36 answers,
// 6 per tier, Cat @10 / Nachos @25 fixes included — the original
// 14 prompts carried over unchanged, 52 added 2026-12-03 when the
// user spotted the repeats), embedded here and exported to
// ~/workspace/word-games-banks/rare-six-bank.json, which the Muse
// testbed embeds — one bank, both platforms. Daily
// selection mirrors the Muse testbed: the seeded block deal
// (see RareSixData.blockPermutation — a block of 11 days deals
// the whole bank once, boundary-repaired so no prompt repeats
// within any rolling 10-day window). Progress is keyed
// "raresix.<yyyy-MM-dd>" per account + date.

struct RareSixPrompt: Equatable {
    let prompt: String
    let bank: [BankedAnswer]
}

enum RareSixData {
    static let promptsPerDay = 6
    static let secondsPerPrompt = 25
    static let maxTotal = 600

    private static let raw: [(String, String)] = [
        ("Name a country where cars drive on the left-hand side of the road", "United Kingdom~10~UK,Britain|Ireland~10|Australia~10|Japan~10|India~10|New Zealand~10|South Africa~25|Thailand~25|Malaysia~25|Indonesia~25|Kenya~25|Pakistan~25|Bangladesh~40|Sri Lanka~40|Singapore~40|Jamaica~40|Cyprus~40|Malta~40|Nepal~60|Barbados~60|Bahamas~60|Trinidad and Tobago~60|Guyana~60|Botswana~60|Bhutan~85|Zambia~85|Zimbabwe~85|Fiji~85|Mauritius~85|Maldives~85|Tuvalu~100|Nauru~100|Kiribati~100|Lesotho~100|Eswatini~100~Swaziland|Seychelles~100"),
        ("Name a musical instrument that uses strings to make its sound", "Guitar~10|Violin~10|Piano~10|Harp~10|Cello~10|Banjo~10|Ukulele~25|Mandolin~25|Double Bass~25~Bass|Viola~25|Dulcimer~25|Sitar~25|Lute~40|Lyre~40|Zither~40|Harpsichord~40|Clavichord~40|Autoharp~40|Balalaika~60|Erhu~60|Koto~60|Oud~60|Shamisen~60|Guzheng~60|Hurdy-Gurdy~85~Hurdy Gurdy|Pipa~85|Bouzouki~85|Charango~85|Rebab~85|Theorbo~85|Psaltery~100|Cimbalom~100|Viol~100|Yangqin~100|Veena~100|Nyckelharpa~100"),
        ("Name a play written by William Shakespeare", "Romeo and Juliet~10|Hamlet~10|Macbeth~10|Othello~10|A Midsummer Night's Dream~10~Midsummer Night's Dream|Julius Caesar~10|King Lear~25|The Tempest~25~Tempest|Twelfth Night~25|Much Ado About Nothing~25|As You Like It~25|The Merchant of Venice~25~Merchant of Venice|Richard III~40|Henry V~40|Antony and Cleopatra~40|The Winter's Tale~40~Winter's Tale|Titus Andronicus~40|Coriolanus~40|Cymbeline~60|Troilus and Cressida~60|Measure for Measure~60|All's Well That Ends Well~60|The Comedy of Errors~60~Comedy of Errors|The Taming of the Shrew~60~Taming of the Shrew|Pericles~85|Timon of Athens~85|Love's Labour's Lost~85~Love's Labours Lost|The Merry Wives of Windsor~85~Merry Wives of Windsor|The Two Gentlemen of Verona~85~Two Gentlemen of Verona|King John~85|Henry VI Part One~100~Henry VI Part 1|Henry VI Part Two~100~Henry VI Part 2|Henry VI Part Three~100~Henry VI Part 3|Henry IV Part One~100~Henry IV Part 1|Henry IV Part Two~100~Henry IV Part 2|Henry VIII~100"),
        ("Name a board game that is played with dice", "Monopoly~10|Snakes and Ladders~10~Chutes and Ladders|Backgammon~10|The Game of Life~10~Game of Life,Life|Risk~10|Yahtzee~10|Ludo~25|Clue~25~Cluedo|Sorry~25~Sorry!|Trouble~25|Catan~25~Settlers of Catan|Parcheesi~25|Bunco~40|Farkle~40|Shut the Box~40|King of Tokyo~40|Qwixx~40|Liar's Dice~40~Perudo|Balut~60|Sic Bo~60|Cee-lo~60~Cee Lo|Hazard~60|Chicago~60|Pig~60|Mia~85|Crown and Anchor~85|Tenzi~85|Klondike~85|Midshipman~85|Cho-han~85~Cho Han|Chuck-a-luck~100~Chuck a Luck|Grand Hazard~100|Passe-dix~100~Passe Dix|Kismet~100|Cosmic Wimpout~100|Left Center Right~100~LCR"),
        ("Name a food that is made from corn", "Popcorn~10|Corn on the Cob~10|Cornbread~10|Tortilla~10|Corn Chips~10~Tortilla Chips|Polenta~10|Grits~25|Tamales~25|Corn Flakes~25~Cornflakes|Corn Chowder~25|Creamed Corn~25|Nachos~25|Hush Puppies~40|Corn Fritters~40|Elote~40|Corn Pudding~40|Johnnycakes~40~Johnny Cakes|Succotash~40|Hominy~60|Pozole~60|Corn Nuts~60|Spoon Bread~60|Corn Dodgers~60|Masa~60|Kettle Corn~85|Caramel Corn~85|Cornmeal Mush~85~Mush|Esquites~85|Pupusas~85|Atole~85|Pinole~100|Tejuino~100|Chicos~100|Huitlacoche~100|Samp~100|Ashcakes~100~Ash Cakes"),
        ("Name an animal that eats fish", "Bear~10|Penguin~10|Cat~10|Seal~10|Dolphin~10|Shark~10|Osprey~25|Heron~25|Kingfisher~25|Otter~25|Pelican~25|Sea Lion~25|Cormorant~40|Puffin~40|Mink~40|Crocodile~40|Alligator~40|Orca~40~Killer Whale|Merganser~60|Gannet~60|Loon~60|Egret~60|Stork~60|Barracuda~60|Grebe~85|Skua~85|Anhinga~85|Water Snake~85|Piranha~85|Tern~85|Dipper~100~American Dipper|Frigatebird~100|Jaeger~100~Parasitic Jaeger|Fishing Cat~100|Crab Plover~100~Crab-plover|Shoebill~100"),
        ("Name an everyday object that contains a lens", "Glasses~10~Eyeglasses,Spectacles|Camera~10|Sunglasses~10|Telescope~10|Microscope~10|Binoculars~10|Magnifying Glass~25|Contact Lens~25~Contact Lenses|Projector~25|Smartphone~25~Phone|Webcam~25|Flashlight~25~Torch|Kaleidoscope~40|Periscope~40|Monocular~40|Peephole~40|Lighthouse~40|Headlamp~40|Endoscope~60|Opera Glasses~60|Camcorder~60|Doorbell Camera~60|Dashcam~60|Action Camera~60~GoPro|Jeweler's Loupe~85~Loupe|Magnifying Lamp~85|Borescope~85|Film Projector~85|VR Headset~85|Reading Glasses~85|Overhead Projector~100|Slide Projector~100|Photographic Enlarger~100~Enlarger|Ophthalmoscope~100|Otoscope~100|Retinoscope~100"),
        ("Name a capital city in Europe", "London~10|Paris~10|Rome~10|Madrid~10|Berlin~10|Amsterdam~10|Vienna~25|Dublin~25|Lisbon~25|Athens~25|Brussels~25|Stockholm~25|Oslo~40|Copenhagen~40|Helsinki~40|Warsaw~40|Prague~40|Budapest~40|Bucharest~60|Sofia~60|Zagreb~60|Bratislava~60|Ljubljana~60|Reykjavik~60|Tallinn~85|Riga~85|Vilnius~85|Valletta~85|Nicosia~85|Podgorica~85|Vaduz~100|Andorra la Vella~100|San Marino~100|Monaco~100|Skopje~100|Chisinau~100"),
        ("Name a fruit that grows on a tree", "Apple~10|Pear~10|Peach~10|Plum~10|Cherry~10|Lemon~10|Orange~25|Mango~25|Avocado~25|Fig~25|Olive~25|Apricot~25|Nectarine~40|Persimmon~40|Pomegranate~40|Guava~40|Coconut~40|Date~40|Quince~60|Loquat~60|Mulberry~60|Lychee~60|Rambutan~60|Breadfruit~60|Jackfruit~85|Durian~85|Mangosteen~85|Longan~85|Tamarind~85|Starfruit~85~Carambola|Jabuticaba~100|Medlar~100|Sapodilla~100|Pawpaw~100|Ackee~100|Serviceberry~100"),
        ("Name something you might find inside a kitchen drawer", "Fork~10|Knife~10|Spoon~10|Scissors~10|Bottle Opener~10|Can Opener~10|Spatula~25|Whisk~25|Corkscrew~25|Tongs~25|Peeler~25~Potato Peeler|Measuring Cups~25|Measuring Spoons~40|Chopsticks~40|Straws~40|Rubber Bands~40|Matches~40|Tape~40|Garlic Press~60|Zester~60|Skewers~60|Toothpicks~60|Funnel~60|Chip Clips~60~Bag Clips|Melon Baller~85|Egg Slicer~85|Meat Thermometer~85|Trivet~85|Twist Ties~85|Takeout Menus~85|Cherry Pitter~100|Butter Curler~100|Egg Topper~100|Grapefruit Spoon~100|Lobster Pick~100|Corn Holders~100"),
        ("Name a sport that is played without a ball", "Running~10|Swimming~10|Cycling~10|Boxing~10|Skiing~10|Ice Skating~10|Wrestling~25|Judo~25|Karate~25|Fencing~25|Archery~25|Rowing~25|Surfing~40|Snowboarding~40|Gymnastics~40|Weightlifting~40|Rock Climbing~40~Climbing|Kayaking~40|Canoeing~60|Sailing~60|Diving~60|Taekwondo~60|Figure Skating~60|Horse Racing~60|Curling~85|Darts~85|Luge~85|Bobsleigh~85~Bobsled|Ski Jumping~85|Speed Skating~85|Sumo~100|Aikido~100|Modern Pentathlon~100|Artistic Swimming~100~Synchronized Swimming|Skeleton~100|Skijoring~100"),
        ("Name a colour someone might paint a bedroom wall", "White~10|Black~10|Grey~10~Gray|Blue~10|Green~10|Pink~10|Beige~25|Navy~25|Teal~25|Red~25|Cream~25|Charcoal~25|Sage~40|Blush~40|Burgundy~40|Mustard~40|Lavender~40|Taupe~40|Coral~60|Turquoise~60|Mint~60|Olive~60|Peach~60|Ivory~60|Periwinkle~85|Chartreuse~85|Cerulean~85|Maroon~85|Khaki~85|Salmon~85|Vermilion~100|Ochre~100|Umber~100|Sienna~100|Greige~100|Fuchsia~100"),
        ("Name an animal that lives in the desert", "Camel~10|Scorpion~10|Coyote~10|Rattlesnake~10|Meerkat~10|Roadrunner~10|Fennec Fox~25|Kangaroo Rat~25|Jackrabbit~25|Desert Tortoise~25|Vulture~25|Tarantula~25|Gila Monster~40|Sidewinder~40|Horned Lizard~40|Sand Cat~40|Jerboa~40|Oryx~40|Addax~60|Caracal~60|Kit Fox~60|Burrowing Owl~60|Elf Owl~60|Spadefoot Toad~60|Thorny Devil~85|Bilby~85|Dunnart~85|Camel Spider~85|Darkling Beetle~85|Deathstalker~85~Deathstalker Scorpion|Saharan Silver Ant~100~Silver Ant|Fogstand Beetle~100~Namib Desert Beetle|Cartwheeling Spider~100~Flic-flac Spider,Flic Flac Spider|Golden Mole~100|Rock Hyrax~100|Web-footed Gecko~100~Web Footed Gecko"),
        ("Name a famous river anywhere in the world", "Nile~10|Amazon~10|Mississippi~10|Thames~10|Danube~10|Seine~10|Rhine~25|Volga~25|Yangtze~25|Ganges~25|Mekong~25|Rio Grande~25|Yellow River~40~Huang He|Euphrates~40|Tigris~40|Congo~40|Niger~40|Colorado River~40~Colorado|Brahmaputra~60|Indus~60|Zambezi~60|Yukon~60|Hudson~60|Missouri River~60~Missouri|Lena~85|Ob~85|Orinoco~85|Irrawaddy~85|St Lawrence~85~Saint Lawrence|Mackenzie~85|Salween~100|Tocantins~100|Essequibo~100|Blue Nile~100|White Nile~100|Orange River~100"),
        ("Name a breed of dog", "Labrador Retriever~10~Lab|German Shepherd~10|Golden Retriever~10|Poodle~10|Bulldog~10|Beagle~10|Dachshund~25~Wiener Dog|Border Collie~25|Australian Shepherd~25|Boxer~25|Siberian Husky~25~Husky|Pembroke Welsh Corgi~25~Corgi|Great Dane~40|Doberman Pinscher~40~Doberman|Rottweiler~40|Shih Tzu~40|Chihuahua~40|Pomeranian~40|Akita~60|Shiba Inu~60|Bernese Mountain Dog~60|Basset Hound~60|Dalmatian~60|Chow Chow~60|Basenji~85|Norwegian Elkhound~85|Irish Wolfhound~85|Saluki~85|Whippet~85|Borzoi~85|Azawakh~100|Kooikerhondje~100|Mudi~100|Xoloitzcuintli~100~Xolo|Norwegian Lundehund~100|Otterhound~100"),
        ("Name a type of cheese", "Cheddar~10|Mozzarella~10|Swiss Cheese~10~Swiss|Parmesan~10|American Cheese~10|Provolone~10|Gouda~25|Brie~25|Pepper Jack~25|Monterey Jack~25|Colby~25|Muenster~25|Camembert~40|Feta~40|Havarti~40|Asiago~40|Pecorino Romano~40|Gruyere~40|Manchego~60|Taleggio~60|Fontina~60|Emmental~60|Limburger~60|Roquefort~60|Cotija~85|Queso Fresco~85|Halloumi~85|Paneer~85|Jarlsberg~85|Wensleydale~85|Casu Marzu~100|Pule~100|Milbenkase~100|Yarg~100|Stinking Bishop~100|Caciocavallo Podolico~100"),
        ("Name a type of pasta", "Spaghetti~10|Penne~10|Macaroni~10|Fettuccine~10|Lasagna~10|Rotini~10|Rigatoni~25|Ziti~25|Angel Hair~25|Linguine~25|Farfalle~25~Bow Tie|Fusilli~25|Orzo~40|Gnocchi~40|Tagliatelle~40|Pappardelle~40|Bucatini~40|Conchiglie~40~Shells|Orecchiette~60|Gemelli~60|Cavatappi~60|Ditalini~60|Radiatore~60|Campanelle~60|Strozzapreti~85|Trofie~85|Paccheri~85|Mafaldine~85|Casarecce~85|Anellini~85|Corzetti~100|Busiate~100|Filindeu~100|Sagne~100|Lorighittas~100|Cencioni~100"),
        ("Name a type of tree", "Oak~10|Pine~10|Maple~10|Apple Tree~10|Cherry Tree~10|Birch~10|Willow~25|Elm~25|Palm Tree~25|Cedar~25|Redwood~25|Spruce~25|Ash Tree~40|Poplar~40|Walnut Tree~40|Chestnut Tree~40|Magnolia~40|Juniper~40|Giant Sequoia~60~Sequoia|Cypress~60|Hickory~60|Beech~60|Linden~60|Quaking Aspen~60~Aspen|Baobab~85|Banyan~85|Ginkgo~85|Ebony Tree~85|Teak~85|Jacaranda~85|Wollemi Pine~100|Bristlecone Pine~100|Dragon Blood Tree~100~Socotra Dragon Tree|Monkey Puzzle Tree~100|Kauri~100|Manchineel~100"),
        ("Name a breed of cat", "Persian~10|Siamese~10|Maine Coon~10|British Shorthair~10|Bengal~10|Ragdoll~10|Scottish Fold~25|Sphynx~25|Russian Blue~25|Abyssinian~25|Burmese~25|American Shorthair~25|Norwegian Forest Cat~40|Turkish Angora~40|Devon Rex~40|Cornish Rex~40|Manx~40|Himalayan~40|Savannah~60|Chartreux~60|Birman~60|Tonkinese~60|Oriental Shorthair~60|Egyptian Mau~60|Selkirk Rex~85|LaPerm~85|Kurilian Bobtail~85|Peterbald~85|Singapura~85|Korat~85|Sokoke~100|Khao Manee~100|Lykoi~100~Werewolf Cat|Minskin~100|Bambino~100|Elf Cat~100"),
        ("Name a type of berry", "Strawberry~10|Blueberry~10|Raspberry~10|Blackberry~10|Cranberry~10|Grape~10|Blackcurrant~25|Redcurrant~25|Boysenberry~25|Elderberry~25|Gooseberry~25|Mulberry~25|Lingonberry~40|Huckleberry~40|Bilberry~40|Acai Berry~40~Acai|Goji Berry~40|Tayberry~40|Marionberry~60|Loganberry~60|Salmonberry~60|Chokeberry~60|Sea Buckthorn Berry~60|Juniper Berry~60|Thimbleberry~85|Saskatoon Berry~85~Juneberry|Buffaloberry~85|Dewberry~85|Olallieberry~85|Wineberry~85|Bunchberry~100|Crowberry~100|Snowberry~100|Bearberry~100|Hackberry~100|Mayhaw Berry~100~Mayhaw"),
        ("Name a type of nut", "Peanut~10|Almond~10|Walnut~10|Cashew~10|Pecan~10|Pistachio~10|Hazelnut~25~Filbert|Brazil Nut~25|Macadamia Nut~25~Macadamia|Chestnut~25|Pine Nut~25|Acorn~25|Hickory Nut~40|Beechnut~40|Tiger Nut~40|Candlenut~40|Kola Nut~40|Breadnut~40|Ginkgo Nut~60|Pili Nut~60|Baru Nut~60|Mongongo Nut~60|Hognut~60|Chinquapin~60|Paradise Nut~85|Sapucaia Nut~85|Oiticica Nut~85|Babassu Nut~85|Coquito Nut~85|Dika Nut~85|Ngali Nut~100|Galip Nut~100|Okari Nut~100|Panda Oleosa Nut~100|Karuka Nut~100|Yellowhorn Nut~100"),
        ("Name a breakfast food", "Pancakes~10|Bacon~10|Sausage~10|Toast~10|Cereal~10|Waffles~10|Omelette~25~Omelet|Hash Browns~25|Bagel~25|Muffin~25|Oatmeal~25|French Toast~25|Eggs Benedict~40|Breakfast Burrito~40|Biscuits and Gravy~40|Croissant~40|Yogurt~40|Granola~40|Shakshuka~60|Congee~60|Huevos Rancheros~60|Kedgeree~60|Idli~60|Dosa~60|Chilaquiles~85|Menemen~85|Ful Medames~85|Balaleet~85|Tamago Gohan~85|Natto~85|Kippers~100|Black Pudding~100|Bubble and Squeak~100|Laverbread~100|Pannukakku~100|Haggis~100"),
        ("Name a type of soup", "Tomato Soup~10|Chicken Noodle Soup~10|Vegetable Soup~10|Clam Chowder~10|Potato Soup~10|Minestrone~10|French Onion Soup~25|Broccoli Cheddar Soup~25|Tortilla Soup~25|Lentil Soup~25|Split Pea Soup~25|Corn Chowder~25|Pho~40|Ramen~40|Tom Yum~40|Gazpacho~40|Borscht~40|Miso Soup~40~Miso|Mulligatawny~60|Avgolemono~60|Pozole~60|Bouillabaisse~60|Harira~60|Laksa~60|Solyanka~85|Shchi~85|Ajiaco~85|Sancocho~85|Callaloo Soup~85|Pepper Pot Soup~85|Birds Nest Soup~100~Bird Nest Soup|Turtle Soup~100|Waterzooi~100|Kapusniak~100|Zurek~100|Tarator~100"),
        ("Name a herb or spice used in cooking", "Basil~10|Oregano~10|Parsley~10|Cilantro~10|Rosemary~10|Thyme~10|Cinnamon~25|Paprika~25|Cumin~25|Turmeric~25|Garlic Powder~25|Chili Powder~25|Sage~40|Dill~40|Mint~40|Bay Leaf~40~Bay Leaves|Nutmeg~40|Cardamom~40|Tarragon~60|Marjoram~60|Chives~60|Saffron~60|Star Anise~60|Coriander~60|Fenugreek~85|Sumac~85|Epazote~85|Galangal~85|Annatto~85|Asafoetida~85~Hing|Grains of Paradise~100|Cubeb Pepper~100~Cubeb|Long Pepper~100|Voatsiperifery Pepper~100|Tasmanian Pepperberry~100|Sansho~100"),
        ("Name a farm animal", "Cow~10|Pig~10|Chicken~10|Horse~10|Sheep~10|Goat~10|Duck~25|Donkey~25|Turkey~25|Rabbit~25|Goose~25|Mule~25|Alpaca~40|Llama~40|Ox~40|Water Buffalo~40|Yak~40|Guinea Fowl~40|Emu~60|Ostrich~60|Quail~60|Pheasant~60|Bison~60|Elk~60|Reindeer~85|Camel~85|Zebu~85|Mouflon~85|Vicuna~85|Guanaco~85|Mink~100|Chinchilla~100|Nutria~100|Musk Ox~100|Silver Fox~100|Sable~100"),
        ("Name a tropical fruit", "Mango~10|Pineapple~10|Banana~10|Coconut~10|Papaya~10|Kiwi~10|Guava~25|Passion Fruit~25|Dragon Fruit~25|Lychee~25|Avocado~25|Plantain~25|Jackfruit~40|Durian~40|Mangosteen~40|Rambutan~40|Star Fruit~40~Carambola|Tamarind~40|Breadfruit~60|Soursop~60|Ackee~60|Longan~60|Pomelo~60|Sapodilla~60|Cupuacu~85|Camu Camu~85|Jabuticaba~85|Mamey Sapote~85|Rollinia~85|Peanut Butter Fruit~85|Miracle Fruit~100|Kepel Fruit~100|Gac Fruit~100|Santol~100|Wampee~100|Mabolo~100~Velvet Apple"),
        ("Name a type of tea", "Green Tea~10|Black Tea~10|Chamomile Tea~10~Chamomile|Peppermint Tea~10|Earl Grey~10|Ginger Tea~10|Oolong Tea~25~Oolong|White Tea~25|Rooibos~25|Hibiscus Tea~25|Lemon Tea~25|Jasmine Tea~25|Matcha~40|Darjeeling Tea~40~Darjeeling|Assam Tea~40~Assam|Sencha~40|Masala Chai~40~Chai|Yerba Mate~40|Pu Erh Tea~60~Pu-erh|Genmaicha~60|Hojicha~60|Tieguanyin~60|Dragon Well Tea~60~Longjing|Lapsang Souchong~60|Silver Needle Tea~85|Gyokuro~85|Kukicha~85|Bancha~85|Kangra Tea~85|Purple Tea~85|Da Hong Pao~100|Junshan Yinzhen~100|Ya Shi Xiang~100|Shui Xian~100|Rou Gui~100|Huang Guan Yin~100"),
        ("Name a US state capital", "Sacramento~10|Austin~10|Denver~10|Phoenix~10|Atlanta~10|Boston~10|Nashville~25|Columbus~25|Indianapolis~25|Raleigh~25|Salt Lake City~25|Honolulu~25|Boise~40|Des Moines~40|Little Rock~40|Montgomery~40|Columbia~40|Jackson~40|Springfield~60|Madison~60|Lincoln~60|Bismarck~60|Pierre~60|Helena~60|Juneau~85|Carson City~85|Santa Fe~85|Olympia~85|Salem~85|Frankfort~85|Montpelier~100|Augusta~100|Dover~100|Concord~100|Cheyenne~100|Topeka~100"),
        ("Name a country in Asia", "China~10|Japan~10|India~10|South Korea~10|Thailand~10|Vietnam~10|Indonesia~25|Philippines~25|Malaysia~25|Singapore~25|Pakistan~25|Turkey~25|Bangladesh~40|Nepal~40|Sri Lanka~40|Myanmar~40|Cambodia~40|Saudi Arabia~40|Iran~60|Iraq~60|Israel~60|Kazakhstan~60|Mongolia~60|Laos~60|Uzbekistan~85|Afghanistan~85|Yemen~85|Oman~85|Jordan~85|Lebanon~85|Bhutan~100|Brunei~100|Kyrgyzstan~100|Tajikistan~100|Turkmenistan~100|Timor-Leste~100~East Timor"),
        ("Name a famous mountain peak", "Mount Everest~10~Everest|Mount Kilimanjaro~10~Kilimanjaro|Mount Fuji~10~Fuji|Mont Blanc~10|Matterhorn~10|Denali~10|K2~25|Mount Aconcagua~25~Aconcagua|Mount Rainier~25|Mount Whitney~25|Mount Olympus~25|Mount Elbrus~25|Mount Kosciuszko~40|Mount Kinabalu~40|Mount Kenya~40|Mount Toubkal~40|Mount Damavand~40|Mount Ararat~40|Kangchenjunga~60|Lhotse~60|Makalu~60|Cho Oyu~60|Dhaulagiri~60|Manaslu~60|Nanga Parbat~85|Annapurna~85|Gasherbrum I~85|Broad Peak~85|Shishapangma~85|Mount Vinson~85|Gyachung Kang~100|Gasherbrum II~100|Himalchuli~100|Ngadi Chuli~100|Khula Kangri~100|Mount Tyree~100"),
        ("Name an ocean or a sea", "Pacific Ocean~10|Atlantic Ocean~10|Indian Ocean~10|Mediterranean Sea~10|Caribbean Sea~10|Arctic Ocean~10|Southern Ocean~25|Red Sea~25|North Sea~25|Baltic Sea~25|South China Sea~25|Arabian Sea~25|Bering Sea~40|Sea of Japan~40|Black Sea~40|Caspian Sea~40|Dead Sea~40|Coral Sea~40|Tasman Sea~60|Barents Sea~60|Norwegian Sea~60|Philippine Sea~60|East China Sea~60|Sargasso Sea~60|Labrador Sea~85|Greenland Sea~85|Beaufort Sea~85|Chukchi Sea~85|Kara Sea~85|Laptev Sea~85|East Siberian Sea~100|Banda Sea~100|Arafura Sea~100|Timor Sea~100|Solomon Sea~100|Bismarck Sea~100"),
        ("Name a language spoken in Europe", "English~10|Spanish~10|French~10|German~10|Italian~10|Portuguese~10|Dutch~25|Polish~25|Swedish~25|Norwegian~25|Danish~25|Greek~25|Finnish~40|Czech~40|Hungarian~40|Romanian~40|Bulgarian~40|Croatian~40|Serbian~60|Slovak~60|Ukrainian~60|Catalan~60|Basque~60|Welsh~60|Irish~85|Icelandic~85|Estonian~85|Latvian~85|Lithuanian~85|Slovenian~85|Maltese~100|Luxembourgish~100|Albanian~100|Macedonian~100|Faroese~100|Romani~100"),
        ("Name a famous bridge", "Golden Gate Bridge~10|Brooklyn Bridge~10|Tower Bridge~10|London Bridge~10|Sydney Harbour Bridge~10|Rialto Bridge~10|Ponte Vecchio~25|Charles Bridge~25|Clifton Suspension Bridge~25|Millau Viaduct~25|Humber Bridge~25|Forth Bridge~25|Akashi Kaikyo Bridge~40|George Washington Bridge~40|Mackinac Bridge~40|Verrazzano-Narrows Bridge~40|Bosphorus Bridge~40|Stari Most~40|Oresund Bridge~60|Russky Bridge~60|Jiaozhou Bay Bridge~60|Donghai Bridge~60|Lake Pontchartrain Causeway~60|Confederation Bridge~60|Tsing Ma Bridge~85|Runyang Yangtze River Bridge~85|Xihoumen Bridge~85|Great Belt Bridge~85|Vasco da Gama Bridge~85|Le Pont de Normandie~85|Duge Bridge~100|Sidu River Bridge~100|Pingtang Bridge~100|Yavuz Sultan Selim Bridge~100|Humen Pearl River Bridge~100|Sutong Yangtze River Bridge~100"),
        ("Name a national park in the USA", "Yellowstone National Park~10~Yellowstone|Yosemite National Park~10~Yosemite|Grand Canyon National Park~10~Grand Canyon|Zion National Park~10~Zion|Grand Teton National Park~10~Grand Teton|Great Smoky Mountains National Park~10~Great Smoky Mountains,Smoky Mountains|Acadia National Park~25~Acadia|Glacier National Park~25~Glacier|Arches National Park~25~Arches|Bryce Canyon National Park~25~Bryce Canyon|Olympic National Park~25~Olympic|Rocky Mountain National Park~25~Rocky Mountain|Joshua Tree National Park~40~Joshua Tree|Death Valley National Park~40~Death Valley|Everglades National Park~40~Everglades|Sequoia National Park~40~Sequoia|Kings Canyon National Park~40~Kings Canyon|Denali National Park~40~Denali|Big Bend National Park~60~Big Bend|Badlands National Park~60~Badlands|Mesa Verde National Park~60~Mesa Verde|Shenandoah National Park~60~Shenandoah|Capitol Reef National Park~60~Capitol Reef|Canyonlands National Park~60~Canyonlands|Pinnacles National Park~85~Pinnacles|Lassen Volcanic National Park~85~Lassen Volcanic|North Cascades National Park~85~North Cascades|Isle Royale National Park~85~Isle Royale|Dry Tortugas National Park~85~Dry Tortugas|Biscayne National Park~85~Biscayne|Great Basin National Park~100~Great Basin|Congaree National Park~100~Congaree|White Sands National Park~100~White Sands|Black Canyon of the Gunnison National Park~100~Black Canyon of the Gunnison|Channel Islands National Park~100~Channel Islands|Voyageurs National Park~100~Voyageurs"),
        ("Name a famous waterfall", "Niagara Falls~10|Victoria Falls~10|Angel Falls~10|Iguazu Falls~10|Yosemite Falls~10|Gullfoss~10|Multnomah Falls~25|Rhine Falls~25|Kaieteur Falls~25|Tugela Falls~25|Sutherland Falls~25|Jog Falls~25~Jog|Kuang Si Falls~40|Ban Gioc Falls~40|Havasu Falls~40|Ruby Falls~40|Takakkaw Falls~40|Wallaman Falls~40|Dettifoss~60|Skogafoss~60|Murchison Falls~60|Boyoma Falls~60|Khone Phapheng Falls~60~Khone Falls|Gocta Falls~60|Ribbon Falls~85|Feather Falls~85|Helmcken Falls~85|Hunlen Falls~85|Chitrakote Falls~85|Nohkalikai Falls~85|Vinnufossen~100|Ramnefjellsfossen~100|Mongefossen~100|Kjelfossen~100|Langfossen~100|Mardalsfossen~100"),
        ("Name a famous volcano", "Mount Vesuvius~10~Vesuvius|Mount Etna~10~Etna|Mount St. Helens~10~Mount Saint Helens,Saint Helens,St Helens|Kilauea~10|Mount Fuji~10|Krakatoa~10|Mount Rainier~25|Mauna Loa~25|Mount Kilimanjaro~25|Eyjafjallajokull~25|Popocatepetl~25|Mount Bromo~25|Mount Pinatubo~40|Mount Tambora~40|Mount Pelee~40|Stromboli~40|Mount Merapi~40|Mount Nyiragongo~40|Mount Erebus~60|Mount Yasur~60|Sakurajima~60|Mount Aso~60~Aso|Mount Ontake~60|Mount Unzen~60|Mount Batur~85|Mount Agung~85|Mount Rinjani~85|Mount Semeru~85|Mount Kelud~85|Mount Sinabung~85|Mount Gamkonora~100|Mount Dukono~100|Mount Ibu~100~Ibu|Mount Karangetang~100|Mount Lokon~100|Mount Soputan~100"),
        ("Name a language spoken in Africa", "Arabic~10|Swahili~10|French~10|English~10|Portuguese~10|Hausa~10|Amharic~25|Yoruba~25|Igbo~25|Zulu~25|Somali~25|Oromo~25|Shona~40|Xhosa~40|Tigrinya~40|Malagasy~40|Akan~40|Wolof~40|Bambara~60|Lingala~60|Kinyarwanda~60|Kirundi~60~Rundi|Luganda~60|Chewa~60~Chichewa|Tswana~85|Sotho~85|Swazi~85|Venda~85|Tsonga~85|Ndebele~85|Lozi~100|Bemba~100|Herero~100|Kongo~100|Umbundu~100|Fang~100"),
        ("Name a desert anywhere in the world", "Sahara Desert~10|Gobi Desert~10|Arabian Desert~10|Kalahari Desert~10|Mojave Desert~10|Sonoran Desert~10|Atacama Desert~25|Namib Desert~25|Simpson Desert~25|Great Victoria Desert~25|Syrian Desert~25|Libyan Desert~25|Thar Desert~40|Patagonian Desert~40|Great Basin Desert~40|Chihuahuan Desert~40|Karakum Desert~40|Kyzylkum Desert~40|Taklamakan Desert~60|Dasht-e Kavir~60|Dasht-e Lut~60|Sechura Desert~60|Monte Desert~60|Gibson Desert~60|Tanami Desert~85|Strzelecki Desert~85|Sturt Stony Desert~85|Great Sandy Desert~85|Little Sandy Desert~85|Tirari Desert~85|Rangipo Desert~100|Painted Desert~100|Black Rock Desert~100|Alvord Desert~100|Owyhee Desert~100|Escalante Desert~100"),
        ("Name an island country", "Japan~10|United Kingdom~10~UK|Australia~10|New Zealand~10|Iceland~10|Ireland~10|Philippines~25|Indonesia~25|Cuba~25|Jamaica~25|Sri Lanka~25|Madagascar~25|Cyprus~40|Malta~40|Fiji~40|Papua New Guinea~40|Dominican Republic~40|Haiti~40|Bahamas~60|Barbados~60|Trinidad and Tobago~60|Mauritius~60|Seychelles~60|Maldives~60|Comoros~85|Cape Verde~85~Cabo Verde|Sao Tome and Principe~85|Kiribati~85|Solomon Islands~85|Vanuatu~85|Tuvalu~100|Nauru~100|Palau~100|Marshall Islands~100|Federated States of Micronesia~100~Micronesia|Saint Kitts and Nevis~100"),
        ("Name a capital city in Asia", "Tokyo~10|Beijing~10|Bangkok~10|Seoul~10|Jakarta~10|Manila~10|Hanoi~25|Kuala Lumpur~25|Singapore~25|New Delhi~25|Islamabad~25|Dhaka~25|Kathmandu~40|Colombo~40|Taipei~40|Ulaanbaatar~40|Phnom Penh~40|Vientiane~40|Dili~60|Male~60|Kabul~60|Muscat~60|Doha~60|Riyadh~60|Tashkent~85|Astana~85|Baku~85|Yerevan~85|Tbilisi~85|Kuwait City~85|Bishkek~100|Dushanbe~100|Ashgabat~100|Naypyidaw~100|Thimphu~100|Bandar Seri Begawan~100"),
        ("Name a Disney animated film", "Snow White and the Seven Dwarfs~10|Cinderella~10|The Lion King~10|Beauty and the Beast~10|Aladdin~10|Frozen~10|Sleeping Beauty~25|The Little Mermaid~25|Tarzan~25|Mulan~25|Pocahontas~25|Pinocchio~25|Dumbo~40|Bambi~40|The Jungle Book~40|Lady and the Tramp~40|Peter Pan~40|Alice in Wonderland~40|The Aristocats~60|Robin Hood~60|The Rescuers~60|The Fox and the Hound~60|Oliver and Company~60|Lilo and Stitch~60|The Black Cauldron~85|The Great Mouse Detective~85|Hercules~85|The Hunchback of Notre Dame~85|Atlantis The Lost Empire~85~Atlantis|Treasure Planet~85|The Adventures of Ichabod and Mr Toad~100|Melody Time~100|Make Mine Music~100|Fun and Fancy Free~100|Saludos Amigos~100|The Three Caballeros~100"),
        ("Name a James Bond film", "Goldfinger~10|Skyfall~10|Casino Royale~10|Dr No~10|GoldenEye~10|No Time to Die~10|Thunderball~25|You Only Live Twice~25|Live and Let Die~25|Moonraker~25|Octopussy~25|Die Another Day~25|From Russia with Love~40|On Her Majesty's Secret Service~40|The Spy Who Loved Me~40|For Your Eyes Only~40|A View to a Kill~40|Licence to Kill~40|Tomorrow Never Dies~60|The World Is Not Enough~60|Quantum of Solace~60|Spectre~60|Diamonds Are Forever~60|The Man with the Golden Gun~60|The Living Daylights~85|Never Say Never Again~85|Casino Royale 1967~85|Casino Royale 1954~85|Happy and Glorious~85|Everything or Nothing~85|Becoming Bond~100|The James Bond Story~100|James Bond The First 21 Years~100|30 Years of James Bond~100|James Bond A BAFTA Tribute~100|Bond Girls Are Forever~100"),
        ("Name a famous painter", "Leonardo da Vinci~10|Pablo Picasso~10|Vincent van Gogh~10|Claude Monet~10|Michelangelo~10|Rembrandt van Rijn~10~Rembrandt|Salvador Dali~25|Andy Warhol~25|Frida Kahlo~25|Johannes Vermeer~25|Sandro Botticelli~25|Raphael~25|Edgar Degas~40|Paul Cezanne~40|Pierre-Auguste Renoir~40~Renoir|Edvard Munch~40|Gustav Klimt~40|Jackson Pollock~40|Caravaggio~60|El Greco~60|Henri Matisse~60|Wassily Kandinsky~60|Georgia O'Keeffe~60|Norman Rockwell~60|Artemisia Gentileschi~85|Hilma af Klint~85|Caspar David Friedrich~85|Georges Seurat~85|Paul Gauguin~85|Titian~85|Sofonisba Anguissola~100|Lavinia Fontana~100|Judith Leyster~100|Elisabetta Sirani~100|Michaelina Wautier~100|Clara Peeters~100"),
        ("Name a musical genre", "Pop~10|Rock~10|Hip Hop~10|Country~10|Jazz~10|Classical~10|Blues~25|Electronic~25|Folk~25|Reggae~25|Metal~25~Heavy Metal|Punk~25|Soul~40|Funk~40|Disco~40|Techno~40|House~40|Grunge~40|Bluegrass~60|Ska~60|Dubstep~60|Drum and Bass~60|Ambient~60|Shoegaze~60|Bebop~85|Dixieland~85|Ragtime~85|Barbershop~85|Doo-Wop~85|Surf Rock~85|Chiptune~100|Vaporwave~100|Mathcore~100|Powerviolence~100|Dungeon Synth~100|Nightcore~100"),
        ("Name a Greek god or goddess", "Zeus~10|Hera~10|Poseidon~10|Athena~10|Apollo~10|Aphrodite~10|Ares~25|Artemis~25|Hephaestus~25|Hermes~25|Demeter~25|Dionysus~25|Hades~40|Persephone~40|Hestia~40|Nike~40|Eros~40|Pan~40|Iris~60|Hebe~60|Thanatos~60|Hypnos~60|Nemesis~60|Tyche~60|Morpheus~85|Triton~85|Amphitrite~85|Leto~85|Selene~85|Helios~85|Deimos~100|Phobos~100|Harmonia~100|Eileithyia~100|Boreas~100|Zephyrus~100"),
        ("Name a dinosaur", "Tyrannosaurus Rex~10~T Rex|Triceratops~10|Velociraptor~10|Stegosaurus~10|Brachiosaurus~10|Diplodocus~10|Ankylosaurus~25|Spinosaurus~25|Allosaurus~25|Parasaurolophus~25|Iguanodon~25|Apatosaurus~25|Dilophosaurus~40|Compsognathus~40|Gallimimus~40|Edmontosaurus~40|Corythosaurus~40|Maiasaura~40|Therizinosaurus~60|Deinonychus~60|Baryonyx~60|Oviraptor~60|Protoceratops~60|Styracosaurus~60|Argentinosaurus~85|Giganotosaurus~85|Utahraptor~85|Microraptor~85|Plateosaurus~85|Coelophysis~85|Herrerasaurus~100|Eoraptor~100|Lesothosaurus~100|Heterodontosaurus~100|Psittacosaurus~100|Kulindadromeus~100"),
        ("Name a famous inventor", "Thomas Edison~10|Alexander Graham Bell~10|Nikola Tesla~10|Benjamin Franklin~10|Eli Whitney~10|Samuel Morse~10|Guglielmo Marconi~25|Karl Benz~25|James Watt~25|Louis Pasteur~25|Marie Curie~25|Tim Berners-Lee~25|Alan Turing~40|John Logie Baird~40|Philo Farnsworth~40|Hedy Lamarr~40|Garrett Morgan~40|Patricia Bath~40|Charles Babbage~60|Josephine Cochrane~60|Mary Anderson~60|Stephanie Kwolek~60|Robert Fulton~60|Cyrus McCormick~60|Willis Carrier~85|Percy Spencer~85|Rudolf Diesel~85|Nikolaus Otto~85|Frank Whittle~85|Hans von Ohain~85|Hero of Alexandria~100|Su Song~100|Zhang Heng~100|Al-Jazari~100|Cornelis Drebbel~100|Bartolomeo Cristofori~100"),
        ("Name a fairy-tale or storybook character", "Cinderella~10|Snow White~10|Sleeping Beauty~10|Little Red Riding Hood~10|Hansel~10|Gretel~10|Rapunzel~25|Rumpelstiltskin~25|Goldilocks~25|Puss in Boots~25|The Frog Prince~25|Jack~25|Thumbelina~40|Tom Thumb~40|The Pied Piper~40|The Ugly Duckling~40|The Snow Queen~40|Belle~40~Beauty|Baba Yaga~60|Vasilisa the Beautiful~60~Vasilisa|Dick Whittington~60|The Little Mermaid~60|The Emperor~60|Molly Whuppie~60|Gerda~85|Kai~85|The Little Match Girl~85|The Steadfast Tin Soldier~85|Kate Crackernuts~85|The Firebird~85|Tatterhood~100|Boots~100|Ashlad~100~Askeladden|Valemon~100~White Bear King Valemon|Katie Woodencloak~100|Lord Peter~100"),
        ("Name a superhero", "Superman~10|Batman~10|Spider-Man~10|Wonder Woman~10|Iron Man~10|Captain America~10|Hulk~25~The Hulk|Thor~25|The Flash~25~Flash|Wolverine~25|Black Panther~25|Aquaman~25|Green Lantern~40|Daredevil~40|Doctor Strange~40|Ant-Man~40|The Wasp~40~Wasp|Hawkeye~40|Cyclops~60|Storm~60|Rogue~60|Gambit~60|Nightcrawler~60|Shazam~60|Colossus~85|Martian Manhunter~85|Zatanna~85|Firestorm~85|Vixen~85|The Atom~85~Atom|Ragman~100|Aztek~100|The Question~100|The Creeper~100~Creeper|Animal Man~100|Major Bummer~100"),
        ("Name a famous classical composer", "Ludwig van Beethoven~10~Beethoven|Wolfgang Amadeus Mozart~10~Mozart|Johann Sebastian Bach~10~Bach|Frederic Chopin~10~Chopin|Pyotr Ilyich Tchaikovsky~10~Tchaikovsky|Antonio Vivaldi~10~Vivaldi|George Frideric Handel~25~Handel|Joseph Haydn~25~Haydn|Franz Schubert~25~Schubert|Johannes Brahms~25~Brahms|Claude Debussy~25~Debussy|Igor Stravinsky~25~Stravinsky|Felix Mendelssohn~40~Mendelssohn|Robert Schumann~40~Schumann|Franz Liszt~40~Liszt|Richard Wagner~40~Wagner|Giuseppe Verdi~40~Verdi|Giacomo Puccini~40~Puccini|Gustav Mahler~60~Mahler|Sergei Rachmaninoff~60~Rachmaninoff|Jean Sibelius~60~Sibelius|Edward Elgar~60~Elgar|Edvard Grieg~60~Grieg|Antonin Dvorak~60~Dvorak|Georg Philipp Telemann~85~Telemann|Johann Pachelbel~85~Pachelbel|Tomaso Albinoni~85~Albinoni|Arcangelo Corelli~85~Corelli|Domenico Scarlatti~85~Scarlatti|Christoph Willibald Gluck~85~Gluck|Hildegard von Bingen~100~Hildegard|Josquin des Prez~100~Josquin|William Byrd~100|Thomas Tallis~100|Giovanni Pierluigi da Palestrina~100~Palestrina|Orlando di Lasso~100~Lassus"),
        ("Name a type of dance", "Ballet~10|Hip Hop~10|Salsa~10|Tango~10|Waltz~10|Tap~10~Tap Dance|Breakdancing~25~Breaking|Swing~25|Foxtrot~25|Rumba~25|Cha Cha~25|Samba~25|Paso Doble~40|Quickstep~40|Jive~40|Merengue~40|Bachata~40|Flamenco~40|Krumping~60|Voguing~60|Locking~60|Popping~60|Irish Stepdance~60|Belly Dance~60|Morris Dance~85|Kathak~85|Bharatanatyam~85|Haka~85|Polonaise~85|Mazurka~85|Attan~100|Lezginka~100|Schuhplattler~100|Kecak~100|Rejang~100|Joged~100"),
        ("Name a card game", "Poker~10|Blackjack~10|Uno~10|Solitaire~10|Go Fish~10|Rummy~10|Bridge~25|Hearts~25|Spades~25|Gin Rummy~25|Crazy Eights~25|War~25|Euchre~40|Canasta~40|Pinochle~40|Cribbage~40|Whist~40|Baccarat~40|Durak~60|Scopa~60|Briscola~60|Skat~60|Bezique~60|Piquet~60|Klaberjass~85|Doppelkopf~85|Tarock~85|Mus~85|Truco~85|Preference~85|Karnöffel~100|Madiao~100|Ganjifa~100|Jass~100|Manille~100|Belote~100"),
        ("Name a song by the Beatles", "Hey Jude~10|Let It Be~10|Yesterday~10|Come Together~10|Here Comes the Sun~10|A Hard Day's Night~10|Help~25|Ticket to Ride~25|Eleanor Rigby~25|Yellow Submarine~25|All You Need Is Love~25|I Want to Hold Your Hand~25|Norwegian Wood~40|In My Life~40|Blackbird~40|Revolution~40|Day Tripper~40|We Can Work It Out~40|Rain~60|Tomorrow Never Knows~60|Dear Prudence~60|Happiness Is a Warm Gun~60|I've Just Seen a Face~60|If I Fell~60|And Your Bird Can Sing~85|Doctor Robert~85|The Night Before~85|You Won't See Me~85|I'm Only Sleeping~85|For No One~85|Long Long Long~100|Cry Baby Cry~100|Wild Honey Pie~100|Why Don't We Do It in the Road~100|Maggie Mae~100|Dig It~100"),
        ("Name a gemstone", "Diamond~10|Ruby~10|Emerald~10|Sapphire~10|Opal~10|Amethyst~10|Topaz~25|Garnet~25|Turquoise~25|Jade~25|Onyx~25|Quartz~25|Aquamarine~40|Peridot~40|Citrine~40|Tourmaline~40|Lapis Lazuli~40|Moonstone~40|Tanzanite~60|Alexandrite~60|Morganite~60|Spinel~60|Zircon~60|Agate~60|Bloodstone~85|Carnelian~85|Jasper~85|Malachite~85|Hematite~85|Amber~85|Benitoite~100|Painite~100|Taaffeite~100|Jeremejevite~100|Poudretteite~100|Musgravite~100"),
        ("Name a type of shoe or footwear", "Sneakers~10|Boots~10|Sandals~10|High Heels~10|Flip Flops~10|Slippers~10|Loafers~25|Ballet Flats~25|Oxfords~25|Clogs~25|Moccasins~25|Running Shoes~25|Espadrilles~40|Mary Janes~40|Brogues~40|Chelsea Boots~40|Platform Shoes~40|Hiking Boots~40|Stilettos~60|Wingtips~60|Derby Shoes~60|Chukkas~60|Galoshes~60|Cowboy Boots~60|Mukluks~85|Babouches~85|Juttis~85|Geta Shoes~85~Geta|Tap Shoes~85|Pointe Shoes~85|Chopines~100|Pattens~100|Poulaines~100|Tsarouchia~100|Opankes~100|Winklepickers~100"),
        ("Name a type of hat", "Baseball Cap~10|Beanie~10|Cowboy Hat~10|Sun Hat~10|Top Hat~10|Bucket Hat~10|Fedora~25|Beret~25|Santa Hat~25|Hard Hat~25|Sombrero~25|Panama Hat~25|Bowler Hat~40|Flat Cap~40|Trucker Hat~40|Visor~40|Turban~40|Straw Hat~40|Boater Hat~60|Pork Pie Hat~60|Newsboy Cap~60|Ushanka~60|Deerstalker~60|Pith Helmet~60|Homburg~85|Bicorne~85|Tricorne~85|Cloche Hat~85|Fascinator~85|Kepi~85|Pickelhaube~100|Shako~100|Montera~100|Coonskin Cap~100|Balmoral Bonnet~100|Glengarry~100"),
        ("Name a musical instrument you blow into", "Flute~10|Trumpet~10|Clarinet~10|Saxophone~10|Harmonica~10|Trombone~10|Tuba~25|French Horn~25|Oboe~25|Bassoon~25|Cornet~25|Piccolo~25|English Horn~40|Euphonium~40|Flugelhorn~40|Didgeridoo~40|Pan Flute~40|Ocarina~40|Alphorn~60|Duduk~60|Bansuri~60|Shakuhachi~60|Shofar~60|Kaval~60|Serpent~85|Ophicleide~85|Rackett~85|Cornamuse~85|Zurna~85|Suona~85|Kangling~100|Gyaling~100|Dungchen~100|Karnay~100|Alboka~100|Tabor Pipe~100"),
        ("Name a vehicle", "Car~10|Bus~10|Truck~10|Train~10|Bicycle~10|Motorcycle~10|Airplane~25~Plane|Boat~25|Helicopter~25|Van~25|Taxi~25|Subway Train~25~Subway|Ambulance~40|Fire Truck~40|Tractor~40|Scooter~40|Hot Air Balloon~40|Ferry~40|Tram~60|Gondola~60|Rickshaw~60|Snowmobile~60|Forklift~60|Cement Mixer~60|Trolleybus~85|Monorail~85|Hydrofoil~85|Airship~85|Velocipede~85|Cable Car~85|Bathyscaphe~100|Autogyro~100|Ornithopter~100|Ekranoplan~100|Penny Farthing~100|Dogcart~100"),
        ("Name something made of glass", "Window~10|Mirror~10|Drinking Glass~10|Wine Glass~10|Bottle~10|Eyeglasses~10|Vase~25|Jar~25|Fish Tank~25~Aquarium|Television Screen~25~TV Screen|Car Windshield~25~Windshield|Glass Table~25|Chandelier~40|Perfume Bottle~40|Magnifying Glass~40|Greenhouse~40|Glass Door~40|Picture Frame~40|Beaker~60|Test Tube~60|Prism~60|Glass Beads~60|Stained Glass Window~60|Snow Globe~60|Pipette~85|Kaleidoscope~85|Glass Thermometer~85|Petri Dish~85|Glass Brick~85|Vitrine~85|Alembic~100|Pycnometer~100|Desiccator~100|Liebig Condenser~100|Crookes Tube~100|Glass Armonica~100"),
        ("Name a constellation", "Orion~10|Ursa Major~10|Ursa Minor~10|Cassiopeia~10|Leo~10|Scorpius~10|Taurus~25|Gemini~25|Aries~25|Pisces~25|Aquila~25|Cygnus~25|Lyra~40|Pegasus~40|Andromeda~40|Hercules~40|Perseus~40|Draco~40|Bootes~60|Canis Major~60|Canis Minor~60|Auriga~60|Cepheus~60|Hydra~60|Lynx~85|Camelopardalis~85|Scutum~85|Sextans~85|Vulpecula~85|Lacerta~85|Telescopium~100|Microscopium~100|Fornax~100|Caelum~100|Mensa~100|Pictor~100"),
        ("Name something in our solar system", "Sun~10|Earth~10|Mars~10|Jupiter~10|Saturn~10|Moon~10|Venus~25|Mercury~25|Neptune~25|Uranus~25|Asteroid Belt~25|Pluto~25|Titan~40|Europa~40|Io~40|Ganymede~40|Callisto~40|Halley's Comet~40~Halley|Ceres~60|Enceladus~60|Triton~60|Phobos~60|Deimos~60|Kuiper Belt~60|Eris~85|Haumea~85|Makemake~85|Charon~85|Titania~85|Oberon~85|Sedna~100|Orcus~100|Quaoar~100|Dysnomia~100|Vanth~100|Weywot~100"),
        ("Name a job in a hospital", "Doctor~10|Nurse~10|Surgeon~10|Receptionist~10|Janitor~10|Pharmacist~10|Radiologist~25|Anesthesiologist~25|Pediatrician~25|Cardiologist~25|Physical Therapist~25|Lab Technician~25|Phlebotomist~40|Respiratory Therapist~40|Dietitian~40|Social Worker~40|Medical Coder~40|Orderly~40|Perfusionist~60|Neonatologist~60|Pathologist~60|Cytotechnologist~60|Dosimetrist~60|Genetic Counselor~60|Histotechnologist~85|Neurodiagnostic Technologist~85|Biomedical Engineer~85|Clinical Ethicist~85|Child Life Specialist~85|Medical Physicist~85|Autotransfusionist~100|Cytogeneticist~100|Enterostomal Therapist~100|Orthotist~100|Prosthetist~100|Anesthesia Technologist~100"),
        ("Name a vegetable that grows underground", "Potato~10|Carrot~10|Onion~10|Garlic~10|Sweet Potato~10|Beet~10~Beetroot|Radish~25|Turnip~25|Yam~25|Parsnip~25|Rutabaga~25|Shallot~25|Daikon~40|Horseradish~40|Jicama~40|Cassava~40|Taro~40|Celery Root~40~Celeriac|Salsify~60|Jerusalem Artichoke~60~Sunchoke|Burdock Root~60|Turmeric~60|Lotus Root~60|Water Chestnut~60|Yacon~85|Oca~85|Ulluco~85|Mashua~85|Arrowroot~85|Tiger Nut~85|Mauka~100|Ahipa~100|Arracacha~100|Maca~100|Skirret~100|Pignut~100"),
        ("Name a thing you might find at the beach", "Sand~10|Beach Towel~10|Beach Umbrella~10|Sunscreen~10|Seashell~10|Surfboard~10|Beach Ball~25|Cooler~25|Sunglasses~25|Flip Flops~25|Lifeguard Stand~25|Seagull~25|Jellyfish~40|Starfish~40|Sandcastle~40|Beach Chair~40|Snorkel~40|Kite~40|Driftwood~60|Seaweed~60|Hermit Crab~60|Metal Detector~60|Tide Pool~60|Dune Grass~60|Beach Glass~85~Sea Glass|Coquina~85|Sand Dollar~85|Horseshoe Crab~85|Ghost Crab~85|Wrack~85|Portuguese Man O War~100|Gooseneck Barnacle~100|Moon Snail~100|Sea Pork~100|Sand Flea~100~Mole Crab|Periwinkle Snail~100"),
        ("Name a punctuation mark or keyboard symbol", "Period~10~Full Stop|Comma~10|Question Mark~10|Exclamation Mark~10~Exclamation Point|At Sign~10|Dollar Sign~10|Colon~25|Semicolon~25|Apostrophe~25|Quotation Mark~25|Hyphen~25|Parentheses~25|Asterisk~40|Ampersand~40|Hashtag~40~Hash Sign,Pound Sign|Percent Sign~40|Slash~40|Backslash~40|Ellipsis~60|Em Dash~60|En Dash~60|Tilde~60|Caret~60|Underscore~60|Interrobang~85|Pilcrow~85~Paragraph Mark|Section Sign~85|Dagger~85|Bullet~85|Pipe~85~Vertical Bar|Obelus~100|Tironian Et~100|Manicule~100|Asterism~100|Diple~100|Hedera~100"),
        ("Name a bird that cannot fly", "Penguin~10|Ostrich~10|Emu~10|Kiwi~10|Dodo~10|Moa~10|Cassowary~25|Greater Rhea~25|Kakapo~25|Weka~25|Flightless Cormorant~25|Flightless Steamer Duck~25|Inaccessible Island Rail~40|Guam Rail~40|Campbell Teal~40|Auckland Teal~40|Southern Takahe~40|Lord Howe Woodhen~40|Titicaca Grebe~60|Junin Grebe~60|Aldabra Rail~60|Wake Island Rail~60|Kosrae Crake~60|Tahiti Rail~60|Snoring Rail~85|Invisible Rail~85|Calayan Rail~85|Okinawa Rail~85|New Guinea Flightless Rail~85|Gough Island Moorhen~85|Ascension Crake~100|Saint Helena Rail~100|Chatham Rail~100|Dieffenbach's Rail~100|Hawkins's Rail~100|Falkland Steamer Duck~100"),
    ]

    static let all: [RareSixPrompt] = raw.map {
        RareSixPrompt(prompt: $0.0, bank: BankParser.parse($0.1))
    }

    /// Days per deal block: the whole bank (66 prompts) dealt
    /// six a day = 11 days per block.
    static let blockDays = 11

    private static var cachedBlock: (block: Int, permutation: [Int])?

    /// The block's final permutation of bank indices. Block 0 is
    /// the plain seeded shuffle; every later block is that
    /// block's seeded shuffle BOUNDARY-REPAIRED against the
    /// previous block's final permutation (see
    /// repairPermutation), so the chain is computed forward from
    /// block 0 — a shuffle plus a short repair scan per block —
    /// and the latest block is cached for repeat calls.
    static func blockPermutation(_ block: Int) -> [Int] {
        guard block >= 0 else {
            // Pre-1970 dates never occur in the app (the pager
            // reaches back five days); the deal is defined for
            // dayNumber >= 0.
            return SeededShuffle.shuffle(Array(0..<all.count),
                                         seed: SeededShuffle.fnv1a("raresix-block-\(block)"))
        }
        if let cachedBlock, cachedBlock.block == block {
            return cachedBlock.permutation
        }
        var previous: [Int]?
        var start = 0
        if let cachedBlock, cachedBlock.block < block {
            previous = cachedBlock.permutation
            start = cachedBlock.block + 1
        }
        var permutation: [Int] = []
        for b in start...block {
            let base = SeededShuffle.shuffle(Array(0..<all.count),
                                             seed: SeededShuffle.fnv1a("raresix-block-\(b)"))
            permutation = previous.map { repairPermutation(base, previous: $0) } ?? base
            previous = permutation
        }
        cachedBlock = (block, permutation)
        return permutation
    }

    /// The boundary repair (deterministic — the same scan order
    /// on both platforms, so the permutations are identical):
    /// for each of the new block's first nine days (day j), any
    /// dealt prompt that the previous block dealt on its days
    /// j+2...10 — the prompts within nine days of it — is
    /// swapped with the nearest later prompt that is not itself
    /// in conflict for day j and whose own day creates no new
    /// conflict. After the repair, a prompt dealt on the
    /// previous block's last days cannot reappear until it is
    /// at least ten days later: NO prompt repeats within any
    /// rolling 10-day window, across block boundaries included.
    private static func repairPermutation(_ permutation: [Int], previous: [Int]) -> [Int] {
        func conflictSet(day j: Int) -> Set<Int> {
            Set(previous[((j + 2) * promptsPerDay)...])
        }
        var out = permutation
        for i in 0..<((blockDays - 2) * promptsPerDay) {
            let j = i / promptsPerDay
            let conflicts = conflictSet(day: j)
            guard conflicts.contains(out[i]) else { continue }
            var swapped = false
            for k in (i + 1)..<out.count {
                if conflicts.contains(out[k]) { continue }
                let kj = k / promptsPerDay
                if kj < blockDays - 2 && conflictSet(day: kj).contains(out[i]) { continue }
                out.swapAt(i, k)
                swapped = true
                break
            }
            if !swapped {
                for k in (i + 1)..<out.count where !conflicts.contains(out[k]) {
                    out.swapAt(i, k)
                    break
                }
            }
        }
        return out
    }

    /// The day's six prompt indices, in deal order.
    static func dailyPromptIndices(date: Date) -> [Int] {
        let day = Int(date.timeIntervalSince1970 / 86400)
        let block = day >= 0 ? day / blockDays : (day - (blockDays - 1)) / blockDays
        let offset = day - block * blockDays
        let permutation = blockPermutation(block)
        let start = offset * promptsPerDay
        return Array(permutation[start..<(start + promptsPerDay)])
    }

    /// The day's six prompts, in deal order.
    static func dailyPrompts(date: Date) -> [RareSixPrompt] {
        dailyPromptIndices(date: date).map { all[$0] }
    }
}

/// One prompt's outcome: a matched answer and its points, or a
/// timeout (no answer, 0 points).
struct RareSixResult: Codable, Equatable {
    var answer: String?
    var points: Int
    var timedOut: Bool
}

/// The moment right after a prompt resolves: the matched answer and
/// the rarity tier it landed in, shown big before the next prompt —
/// the tier reveal that makes answering feel like a game moment
/// rather than submitting a form. Also covers timeouts (no answer,
/// 0 points). Purely presentational: the result itself is recorded
/// and persisted exactly as before.
struct RareSixReveal: Equatable {
    var answer: String?
    var tierLabel: String
    var points: Int
    var timedOut: Bool
}

/// A whole day's Rare Six state, persisted per account + date.
struct RareSixDayState: Codable, Equatable {
    var results: [RareSixResult?] = Array(repeating: nil, count: RareSixData.promptsPerDay)

    var total: Int { results.reduce(0) { $0 + ($1?.points ?? 0) } }
    var finished: Bool { results.allSatisfy { $0 != nil } }
    /// Index of the prompt currently in play (== promptsPerDay when done).
    var currentIndex: Int { results.firstIndex { $0 == nil } ?? RareSixData.promptsPerDay }
}

/// Per-date Rare Six progress, keyed "raresix.<yyyy-MM-dd>" (new id — see header).
enum RareSixProgress {
    private static func key(date: Date) -> String {
        "acct.\(AuthManager.currentStorageKey).raresix.\(GameCalendar.key(for: date))"
    }
    static func load(date: Date) -> RareSixDayState {
        guard let data = UserDefaults.standard.data(forKey: key(date: date)),
              let state = try? JSONDecoder().decode(RareSixDayState.self, from: data),
              state.results.count == RareSixData.promptsPerDay
        else { return RareSixDayState() }
        return state
    }
    static func save(_ state: RareSixDayState, date: Date) {
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: key(date: date))
        }
    }
}

/// Reports the prompt card's measured height up to the stage,
/// which sizes the resolved-rows strip against it (see
/// RareSixView.promptStage).
private struct RareSixPromptCardHeightKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = max(value, nextValue())
    }
}

struct RareSixView: View {
    @Binding var selectedDate: Date

    @State private var dayState = RareSixDayState()
    @State private var typed = ""
    @State private var message = ""
    @State private var reveal: RareSixReveal?
    @State private var secondsLeft = RareSixData.secondsPerPrompt
    @State private var isActive = false
    @State private var canPlay = true
    @State private var freeGamesLeft = PremiumAccess.freeGamesLeft
    // Item F animation pass (restoration): prompt-card transitions,
    // a smoothly draining + pulsing countdown, count-up reveal
    // points, a celebration beat for the top tiers, animated dots.
    @State private var pulseOn = false
    @State private var displayedPoints = 0
    @State private var celebrate = false
    /// The prompt card's measured height, reported by the card
    /// itself (see promptStage): the resolved-rows strip is
    /// sized against it, so the strip — never the keyboard —
    /// absorbs whatever space the card leaves.
    @State private var promptCardHeight: CGFloat = 190
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var prompts: [RareSixPrompt] { RareSixData.dailyPrompts(date: selectedDate) }

    var body: some View {
        VStack(spacing: 12) {
            DatePagerView(selectedDate: $selectedDate)

            // No free-games counter on the game screen — only the
            // last-5-games countdown (full status lives in Account).
            if canPlay && PremiumAccess.showCountdownWarning {
                FreeGamesCountdownView(freeGamesLeft: freeGamesLeft)
            }

            if canPlay {
                // playContent is NOT wrapped in a ScrollView at
                // this level: the prompt stage is a fixed column
                // (prompt card / resolved rows with an explicit
                // capped height / spacer-pinned custom-keyboard
                // entry —
                // see promptStage), and the reveal/results keep
                // their own ScrollViews. No system TextField exists
                // anywhere in this game (2026-12-02 custom-keyboard
                // rebuild), so the focus-scrolling and
                // keyboard-avoidance collapses of the earlier
                // builds have no trigger left.
                playContent
                    .padding(.horizontal)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85),
                               value: dayState.currentIndex)
                    .animation(reduceMotion ? nil : .spring(response: 0.4, dampingFraction: 0.85),
                               value: reveal != nil)
            } else {
                Spacer(minLength: 0)
                ProLockView(gameTitle: "Rare Six") {
                    PremiumAccess.buyProTestPurchase()
                    refreshAccess()
                }
                    .padding(.horizontal)
                Spacer(minLength: 0)
            }
        }
        // Explicit full-screen background (Item 4 fix, extended to
        // Rare Six at the user's order — same defect as Draft
        // Five, same shared pattern: both typed-answer games painted
        // NO background of their own, so when the layout shrank,
        // the unpainted area showed through as BLACK). The system
        // background now fills the entire screen — ignoring the
        // safe area, so it also covers the region the tab scaffold
        // insets. (The later black/void defects were layout
        // collapses, not paint — focus scrolling, then the flexible
        // middle squeezed by the system keyboard's avoidance; both
        // triggers are gone with the fixed column + custom keyboard
        // rebuild; see the body and promptStage.)
        // TOP-anchored (fix: date headings aligned, 2026-12-02):
        // this frame used to centre the column vertically (the
        // frame's default alignment), so on a short stage the
        // whole game — date pager included — floated far below
        // where Word Trio's pager sits, with a dead band under
        // the keyboard to match. Every game root now claims the
        // full height and pins its content to the TOP, so the
        // shared pager lands at the identical position in every
        // game and the stage's flexible elements (here, the
        // pinning spacer above the entry section — the unified
        // keyboard itself is a fixed 279pt and never stretches)
        // absorb all the slack at the bottom.
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color(uiColor: .systemBackground).ignoresSafeArea())
        // Same stale-warning rule as Draft Five: a refusal belongs
        // to the answer that earned it — any change to the entry
        // text clears it immediately.
        .onChange(of: typed) { _, _ in
            if !message.isEmpty { message = "" }
        }
        .onAppear {
            loadGame()
            refreshAccess()
            isActive = true
        }
        .onDisappear { isActive = false }
        .onReceive(timer) { _ in tick() }
    }

    @ViewBuilder
    private var playContent: some View {
        if let reveal {
            ScrollView { revealContent(reveal) }
        } else if dayState.finished {
            ScrollView { resultsContent }
        } else {
            promptStage
                .id(dayState.currentIndex)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)))
        }
    }

    /// The answering moment, staged like a game rather than a
    /// form: one card holding the prompt big and centred, the 25
    /// seconds as a draining ring around the countdown number, and
    /// the in-app custom keyboard for the answer.
    /// The stage is one fixed column (2026-12-02 rebuild, same
    /// defect family as Draft Five): the prompt card is pinned at
    /// the top and ALWAYS visible, the already-resolved rows sit
    /// in a content-CAPPED strip in the middle, and the answer
    /// entry — display bar + custom keyboard — is pinned at the
    /// bottom. There is no system TextField anywhere in this game
    /// any more, so the system keyboard's avoidance can never
    /// shrink the column or push the fixed rows off screen, which
    /// is what left the title and pager over a black void in the
    /// earlier builds.
    ///
    /// Height budget (fix: the dead band, 2026-12-02; pinned
    /// 2026-12-04): the resolved strip used to claim ALL the
    /// slack with a greedy maxHeight frame — on a fresh stage
    /// the strip was empty and invisible, the column centred
    /// itself, and a band of dead black sat between the SPACE
    /// row and the nav in the user's screenshot. The strip now
    /// takes only its content's height (zero on the first
    /// prompt). The unified keyboard does NOT stretch — it is a
    /// FIXED 279pt in every game (2026-12-03 unification) — so
    /// the slack is absorbed by a SPACER between the strip and
    /// the entry section, inside a column framed to the stage's
    /// full height: the entry is pinned to the stage's bottom,
    /// exactly as Draft Five's and Twin Two's spacers pin
    /// theirs. (The 2026-12-02 version of this fix claimed the
    /// keyboard flexed to fill the gap; that was true of the
    /// pre-unification keyboard and false ever since, which is
    /// how the band came back BELOW the keyboard in the user's
    /// 2026-12-04 screenshot — the column sized to its content
    /// and the leftover fell under the entry. See promptStage.)
    ///
    /// Keyboard NEVER clipped (user screenshot, 2026-12-02,
    /// Build 411): with the prompt card + three resolved rows +
    /// display bar all up, the fixed-height strip (180) plus the
    /// card ate the stage and the keyboard — which never shrinks
    /// below its unified 279 — overflowed past the stage's
    /// bottom edge, its third row disappearing under the MENU
    /// zone. The stage now MEASURES itself and the prompt card,
    /// and the strip is sized from what remains AFTER the entry
    /// section's full minimum is reserved: the strip gives way
    /// first (down to zero, its rows scrolling internally), the
    /// pinning spacer collapses to zero alongside it, and the
    /// keyboard is whole at all times.
    private var promptStage: some View {
        let idx = min(dayState.currentIndex, prompts.count - 1)
        return GeometryReader { geo in
            VStack(spacing: 12) {
                promptCard(idx: idx)
                    .background(GeometryReader { cardGeo in
                        Color.clear.preference(
                            key: RareSixPromptCardHeightKey.self,
                            value: cardGeo.size.height)
                    })

                ScrollView {
                    resolvedList(upTo: idx)
                }
                .frame(height: resolvedListHeight(upTo: idx, stageHeight: geo.size.height))

                // The pin (fix: the dead band BELOW the keyboard,
                // user screenshot 2026-12-04): this spacer — the
                // same pattern Draft Five and Twin Two use in
                // their full-height columns — absorbs ALL the
                // stage's leftover height HERE, between the
                // resolved strip and the entry, so the entry
                // section (display bar + fixed 279pt keyboard)
                // sits at the very bottom of the stage. Without
                // it the column above sized to its content and
                // every leftover point fell BELOW the entry,
                // leaving a dead black band under the SPACE row
                // (a measured ~120pt between the SPACE row and
                // the MENU bar's rule in the screenshot). The
                // spacer takes only leftover: resolvedListHeight
                // has already reserved the entry's full height
                // before sizing the strip, so when the stage is
                // tight the spacer collapses to zero and the
                // strip gives way — the keyboard is never
                // clipped and never floats.
                Spacer(minLength: 0)

                entrySection
            }
            // Padding FIRST, then the full-stage frame: the
            // frame makes the (padded) column exactly the
            // stage's height, so the spacer above gets real
            // leftover to absorb and the entry's bottom lands
            // 8pt above the stage's bottom edge. (Frame-then-
            // padding would stack the 16pt of padding ON TOP of
            // the stage height and push the keyboard 8pt low.)
            .padding(.vertical, 8)
            .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
        }
        .onPreferenceChange(RareSixPromptCardHeightKey.self) { height in
            if height > 0 { promptCardHeight = height }
        }
    }

    /// Height of the resolved-rows strip: its content height
    /// (~60pt per resolved row, capped at three rows — beyond
    /// that it scrolls), AND no more than the stage leaves after
    /// the fixed budget is paid: the stage's vertical padding
    /// (16), the THREE 12pt column spacings (36 — card→strip,
    /// strip→spacer, spacer→entry; the pinning spacer is a
    /// column element since the 2026-12-04 bottom fix, and its
    /// two spacings are part of the fixed budget so the
    /// reservation stays exact), the measured
    /// prompt card, and the entry section at its minimum —
    /// message slot 20 + gaps 8 + 6 + display bar 52 + the
    /// keyboard's UNIFIED height 279 (3 letter rows × 68 + the
    /// 7pt gaps + the 54 SPACE row; the unified keyboard is a
    /// fixed size, so the reservation is exact). The
    /// strip shrinks to zero before the keyboard loses a point,
    /// and the spacer shrinks to zero before the strip does.
    private func resolvedListHeight(upTo idx: Int, stageHeight: CGFloat) -> CGFloat {
        let rows = dayState.results.prefix(idx).compactMap { $0 }.count
        let content = min(CGFloat(rows) * 60, 180)
        let entryReserve: CGFloat = 20 + 8 + 6 + 52 + 279
        let available = stageHeight - 16 - 36 - promptCardHeight - entryReserve
        return min(content, max(0, available))
    }

    /// The prompt card: which prompt this is, the progress dots,
    /// the running score, the draining countdown ring and the
    /// prompt itself — always on screen while answering.
    private func promptCard(idx: Int) -> some View {
        let prompt = prompts[idx]
        return VStack(spacing: 14) {
            HStack {
                MicroLabel(text: "Prompt \(idx + 1) of \(RareSixData.promptsPerDay)")
                Spacer()
                progressDots(current: idx)
                Spacer()
                Text("Score: \(dayState.total)")
                    .font(.subheadline.bold())
            }

            timerRing

            // The prompt ALWAYS renders whole (user screenshot,
            // 2026-12-02: "Name a country where cars drive o…"):
            // fixedSize forces the full multi-line height at the
            // card's width — in this flexing column the label was
            // squeezed to one truncated line — and the card holds
            // layout priority over the flexible resolved list, so
            // the list yields, never the prompt. A timed game
            // cannot afford an unreadable prompt.
            Text(prompt.prompt)
                .font(.title2.bold())
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .dottedSurface(cornerRadius: 14)
        .layoutPriority(1)
    }

    /// The answer entry, pinned at the bottom of the stage: any
    /// refusal message, the typed answer in a display bar, and the
    /// in-app custom keyboard (AnswerKeyboardView — its submit key
    /// is a ✓). No system TextField, no focus, no system keyboard:
    /// nothing here can shrink or scroll the game away (see
    /// promptStage).
    private var entrySection: some View {
        VStack(spacing: 8) {
            // The refusal message lives in a FIXED-height slot:
            // the stage's height budget reserves exactly these
            // 20pt whether a message is showing or not, so a
            // refusal appearing can never push the keyboard down
            // (or the layout jump when it clears).
            Text(message)
                .font(.subheadline)
                .foregroundStyle(AppTheme.amber)
                .frame(height: 20)
                .opacity(message.isEmpty ? 0 : 1)
            // Display bar + keyboard are ONE unit: the bar sits
            // directly on the keyboard at the keyboard's own tight
            // rhythm (6pt), nothing floating between them, so the
            // input area reads as a single piece pinned to the
            // bottom of the stage.
            VStack(spacing: 6) {
                AnswerDisplayBar(text: typed, placeholder: "Type your answer")
                AnswerKeyboardView(text: $typed, submitTitle: "✓") { submit() }
            }
        }
    }

    /// The countdown (Dot Matrix): a DOTTED ring — the design's
    /// outline, not a draining arc — with the seconds in red
    /// monospace in the middle. The number alone carries the
    /// urgency (it pulses through the last 5 seconds, below).
    private var timerRing: some View {
        ZStack {
            Circle()
                .stroke(AppTheme.dotted, style: AppTheme.dottedStroke)
            Text("\(secondsLeft)")
                .font(AppTheme.mono(17, weight: .bold))
                .foregroundStyle(AppTheme.red)
        }
        .frame(width: 56, height: 56)
        .animation(.linear(duration: 1), value: secondsLeft)
        // Pulse (scale + fade) through the last 5 seconds; tick()
        // toggles pulseOn once a second down there.
        .scaleEffect(!reduceMotion && secondsLeft <= 5 && pulseOn ? 1.1 : 1.0)
        .opacity(!reduceMotion && secondsLeft <= 5 && pulseOn ? 0.75 : 1.0)
        .animation(.easeInOut(duration: 0.45), value: pulseOn)
    }

    /// One dot per prompt: filled for resolved (green when it
    /// scored, gray when it didn't), ringed for the current prompt,
    /// faint for the ones still to come.
    private func progressDots(current: Int) -> some View {
        HStack(spacing: 6) {
            ForEach(0..<RareSixData.promptsPerDay, id: \.self) { i in
                Circle()
                    .fill(dotColor(for: i, current: current))
                    .frame(width: 8, height: 8)
                    .scaleEffect(i == current && !reduceMotion ? 1.3 : 1.0)
                    .overlay {
                        if i == current {
                            Circle().stroke(AppTheme.red, lineWidth: 1.5)
                                .frame(width: 13, height: 13)
                        }
                    }
            }
        }
        .animation(reduceMotion ? nil : .spring(response: 0.3, dampingFraction: 0.7), value: current)
    }

    private func dotColor(for index: Int, current: Int) -> Color {
        if let result = dayState.results[index] {
            return result.points > 0 ? AppTheme.green : .gray
        }
        return index == current ? AppTheme.red : Color.gray.opacity(0.25)
    }

    /// The tier reveal: the answer, its rarity tier and the points,
    /// sprung in big before the next prompt appears. The next
    /// prompt's timer stays paused while this is up (see tick()), so
    /// the reveal never eats into the player's 25 seconds.
    private func revealContent(_ reveal: RareSixReveal) -> some View {
        VStack(spacing: 10) {
            if reveal.timedOut {
                Text("Out of time")
                    .font(.title.bold())
                Text("No points for that one — on to the next prompt.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            } else {
                Text(reveal.answer ?? "")
                    .font(.title.bold())
                    .multilineTextAlignment(.center)
                Text(reveal.tierLabel)
                    .font(.title3.bold())
                    .foregroundStyle(reveal.points >= 60 ? AppTheme.green : .primary)
                Text("+\(displayedPoints)")
                    .font(AppTheme.mono(44, weight: .bold))
                    .foregroundStyle(reveal.points >= 60 ? AppTheme.green : .primary)
                    .contentTransition(.numericText(countsDown: false))
                if reveal.points >= 85 {
                    Label("Rare air", systemImage: "sparkles")
                        .font(.subheadline.bold())
                        .foregroundStyle(AppTheme.red)
                        .scaleEffect(celebrate && !reduceMotion ? 1.12 : 1.0)
                        .animation(.spring(response: 0.45, dampingFraction: 0.55).repeatCount(3, autoreverses: true),
                                   value: celebrate)
                }
            }
            Text("Score: \(dayState.total)")
                .font(.subheadline.bold())
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .dottedSurface(cornerRadius: 14)
        .padding(.vertical, 8)
        .transition(.scale(scale: 0.92).combined(with: .opacity))
        .onAppear {
            displayedPoints = 0
            celebrate = false
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.9)) {
                displayedPoints = reveal.points
            }
            if reveal.points >= 85 { celebrate = true }
        }
    }

    private var resultsContent: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("You scored \(dayState.total) of \(RareSixData.maxTotal)")
                .font(.title3.bold())

            resolvedList(upTo: prompts.count)

            ShareLink(item: shareText) {
                Label("Share results", systemImage: "square.and.arrow.up")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
            }
            .buttonStyle(RedButtonStyle())
        }
        .padding(.vertical, 8)
    }

    /// Compact rows for the prompts already resolved (0..<count).
    private func resolvedList(upTo count: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<count, id: \.self) { i in
                if let result = dayState.results[i] {
                    HStack(alignment: .top, spacing: 8) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(prompts[i].prompt)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                            Text(result.answer ?? "No answer")
                                .font(.subheadline.bold())
                        }
                        Spacer()
                        Text("\(result.points)")
                            .font(.headline)
                            .foregroundStyle(result.points >= 60 ? AppTheme.green : .primary)
                    }
                    .padding(10)
                    .dottedSurface(cornerRadius: 12)
                }
            }
        }
    }

    private var shareText: String {
        var lines = ["Rare Six — \(GameCalendar.display(for: selectedDate))"]
        for i in prompts.indices {
            if let result = dayState.results[i] {
                let tier = RarityTier.from(points: result.points)?.label ?? ""
                lines.append("\(prompts[i].prompt): \(result.answer ?? "No answer") — \(result.points) (\(tier))")
            }
        }
        lines.append("Total: \(dayState.total) of \(RareSixData.maxTotal)")
        return lines.joined(separator: "\n")
    }

    // MARK: - Play

    private func tick() {
        // The countdown pauses while a tier reveal is on screen, so
        // the reveal never eats into the next prompt's 25 seconds.
        guard isActive, canPlay, reveal == nil, !dayState.finished else { return }
        if secondsLeft <= 5 { pulseOn.toggle() }
        if secondsLeft > 0 { secondsLeft -= 1 }
        if secondsLeft == 0 { resolveTimeout() }
    }

    private func submit() {
        guard canPlay, reveal == nil, !dayState.finished else { return }
        let idx = dayState.currentIndex
        guard idx < prompts.count else { return }
        guard let matched = AnswerMatcher.match(typed, in: prompts[idx].bank) else {
            message = "Not a known answer for this prompt — try again"
            return
        }
        dayState.results[idx] = RareSixResult(answer: matched.canonical,
                                                points: matched.tier.points,
                                                timedOut: false)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            reveal = RareSixReveal(answer: matched.canonical,
                                     tierLabel: matched.tier.label,
                                     points: matched.tier.points,
                                     timedOut: false)
        }
        afterResolve()
    }

    private func resolveTimeout() {
        let idx = dayState.currentIndex
        guard idx < prompts.count else { return }
        dayState.results[idx] = RareSixResult(answer: nil, points: 0, timedOut: true)
        withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
            reveal = RareSixReveal(answer: nil, tierLabel: "", points: 0, timedOut: true)
        }
        afterResolve()
    }

    /// A resolved prompt is real play: it counts this game+date
    /// toward the shared 20 free games (once — the store is
    /// idempotent per game+date), persists the day, and resets the
    /// timer for the next prompt. The tier reveal stays up briefly,
    /// then clears to make way for that next prompt (or the results).
    private func afterResolve() {
        PremiumAccess.recordPlayed(game: .rareSix, date: selectedDate)
        typed = ""
        message = ""
        secondsLeft = RareSixData.secondsPerPrompt
        RareSixProgress.save(dayState, date: selectedDate)
        refreshAccess()
        if dayState.finished {
            recordHistoryIfNeeded()
            ReminderScheduler.cancelRemainingToday(for: .rareSix)
        }
        if reveal != nil {
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 1_800_000_000)
                withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                    reveal = nil
                }
            }
        }
    }

    private func recordHistoryIfNeeded() {
        let key = "acct.\(AuthManager.currentStorageKey).raresix.recorded.\(GameCalendar.key(for: selectedDate))"
        guard !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        GameHistory.record(dateKey: GameCalendar.key(for: selectedDate),
                           game: "Rare Six",
                           detail: "Scored \(dayState.total) of \(RareSixData.maxTotal)",
                           won: dayState.total >= 350)
    }

    private func loadGame() {
        dayState = RareSixProgress.load(date: selectedDate)
        typed = ""
        message = ""
        reveal = nil
        secondsLeft = RareSixData.secondsPerPrompt
    }

    private func refreshAccess() {
        canPlay = PremiumAccess.canPlay(game: .rareSix, on: selectedDate)
        freeGamesLeft = PremiumAccess.freeGamesLeft
    }
}
