import Foundation

/// The symbols a page can have, by group, each with words to find it by. The names are those of SF Symbols, the first word says what the symbol shows.
nonisolated enum SymbolCatalog {
  struct Symbol: Identifiable, Sendable {
    let name: String
    let words: String

    var id: String { name }
    var label: String { words.split(separator: " ").first.map(String.init) ?? name }
  }

  struct Group: Identifiable, Sendable {
    let id: String
    let title: LocalizedStringResource
    let symbols: [Symbol]
  }

  static let groups: [Group] = [
    group("documents", LocalizedStringResource("Documents", table: "Workspace"), documents),
    group("work", LocalizedStringResource("Work and study", table: "Workspace"), work),
    group("planning", LocalizedStringResource("Planning", table: "Workspace"), planning),
    group("people", LocalizedStringResource("People and messages", table: "Workspace"), people),
    group("home", LocalizedStringResource("Home and food", table: "Workspace"), home),
    group("travel", LocalizedStringResource("Travel and places", table: "Workspace"), travel),
    group("nature", LocalizedStringResource("Nature and weather", table: "Workspace"), nature),
    group("health", LocalizedStringResource("Health and sport", table: "Workspace"), health),
    group("media", LocalizedStringResource("Media and play", table: "Workspace"), media),
    group("devices", LocalizedStringResource("Devices and code", table: "Workspace"), devices),
    group("money", LocalizedStringResource("Money and shopping", table: "Workspace"), money),
    group("marks", LocalizedStringResource("Shapes and marks", table: "Workspace"), marks),
  ]

  /// What the symbol shows, for VoiceOver.
  static func label(of name: String) -> String { labels[name] ?? name.replacing(".", with: " ") }

  static func matching(_ text: String) -> [Symbol] {
    let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    guard !words.isEmpty else { return [] }
    return groups.flatMap(\.symbols).filter { symbol in words.allSatisfy { IconWords.contains($0, in: symbol.words) || symbol.name.contains($0) } }
  }

  private static let labels = Dictionary(groups.flatMap(\.symbols).map { ($0.name, $0.label) }) { first, _ in first }

  private static func group(_ id: String, _ title: LocalizedStringResource, _ lines: String) -> Group {
    Group(
      id: id, title: title,
      symbols: lines.split(separator: "\n").map { line in
        let parts = line.split(separator: " ", maxSplits: 1)
        return Symbol(name: String(parts[0]), words: parts.count > 1 ? String(parts[1]) : String(parts[0]))
      })
  }

  private static let documents = """
    doc.text page document text file
    doc document blank file page
    doc.on.doc documents copy pages
    doc.richtext article page picture
    note.text note memo text
    book book read closed
    book.closed book read novel
    books.vertical books library shelf
    text.book.closed textbook guide manual
    menucard menu card recipe
    newspaper newspaper news article
    magazine magazine journal read
    bookmark bookmark mark save
    folder folder files
    tray tray inbox
    tray.full tray inbox full
    archivebox archive box storage
    list.bullet list bullets
    list.number list numbered order
    checklist checklist tasks todo
    list.clipboard clipboard list form
    text.alignleft text paragraph writing
    text.quote quote citation
    quote.opening quotation quote
    signature signature sign contract
    pencil pencil edit write
    scribble.variable sketch draft scribble
    square.and.pencil compose write new
    highlighter highlighter marker
    paperclip paperclip attachment
    """

  private static let work = """
    briefcase briefcase work job business
    building.2 office company buildings
    building.columns bank museum government
    graduationcap graduation study school degree
    backpack backpack school bag
    studentdesk desk school class
    ruler ruler measure
    pencil.and.ruler design tools draft
    function function formula math
    sum sum math total
    x.squareroot root math algebra
    percent percent rate
    brain brain idea mind
    brain.head.profile thinking mind head
    lightbulb idea light bulb
    lightbulb.max bright idea light
    puzzlepiece puzzle piece project
    hammer hammer build tools
    wrench.and.screwdriver tools repair settings
    gearshape gear settings
    chart.bar chart bars statistics
    chart.pie pie chart share
    chart.line.uptrend.xyaxis trend chart growth
    chart.xyaxis.line line chart graph
    tablecells table spreadsheet cells
    rectangle.3.group board groups layout
    square.stack.3d.up layers stack
    flowchart flowchart process diagram
    point.3.connected.trianglepath.dotted network graph links
    atom atom science physics
    testtube.2 test tube chemistry lab
    globe globe world language
    character.book.closed dictionary language words
    """

  private static let planning = """
    calendar calendar date plan
    calendar.badge.clock schedule calendar time
    clock clock time
    alarm alarm wake
    timer timer countdown
    stopwatch stopwatch time race
    hourglass hourglass wait
    bell bell reminder notification
    flag flag goal milestone
    flag.checkered finish race goal
    target target goal aim
    scope scope focus aim
    mappin pin place
    pin pin keep
    checkmark.circle done check complete
    checkmark.seal approved seal
    circle.dashed open pending todo
    exclamationmark.triangle warning attention
    questionmark.circle question help
    info.circle information about
    star star favorite
    trophy trophy win award
    medal medal award
    rosette rosette prize award
    sparkles sparkles new magic
    wand.and.stars magic wand
    bolt bolt energy quick
    flame flame fire hot streak
    tag tag label
    number number hash
    """

  private static let people = """
    person person profile user
    person.2 people two pair
    person.3 people group team
    person.crop.circle contact person avatar
    figure.wave greeting person wave
    figure.2.and.child.holdinghands family parents child
    figure.stand person standing
    hand.raised hand stop
    hand.thumbsup thumb like good
    hands.clap applause clap
    text.bubble message chat text
    bubble.left speech bubble comment
    bubble.left.and.bubble.right conversation chat talk
    envelope envelope mail letter
    paperplane send plane message
    phone phone call
    web.camera webcam video call
    megaphone announcement megaphone
    at at address mail
    heart heart love favorite
    gift gift present birthday
    party.popper party celebration
    birthday.cake cake birthday
    balloon balloon party
    mustache mustache face
    eyes eyes look
    """

  private static let home = """
    house house home
    door.left.hand.open door room open
    bed.double bed sleep bedroom
    sofa sofa living room furniture
    chair.lounge chair lounge furniture
    lamp.desk lamp light desk
    bathtub bath tub bathroom
    shower shower bathroom
    washer washer laundry
    refrigerator refrigerator kitchen
    oven oven kitchen bake
    fork.knife food meal restaurant
    cup.and.saucer coffee tea cup
    mug mug coffee tea
    wineglass wine glass drink
    takeoutbag.and.cup.and.straw takeout food drink
    carrot carrot vegetable food
    fish fish food sea
    frying.pan pan cook kitchen
    key key lock access
    lock lock private secure
    trash trash bin waste
    paintbrush paintbrush paint renovate
    paintpalette palette art color
    scissors scissors cut craft
    pawprint paw pet animal
    dog dog pet
    cat cat pet
    """

  private static let travel = """
    airplane airplane flight travel
    airplane.departure departure flight
    car car drive
    bus bus transport
    tram tram train transport
    train.side.front.car train rail
    ferry ferry boat ship
    sailboat sailboat sea
    bicycle bicycle bike
    scooter scooter ride
    fuelpump fuel gas station
    parkingsign parking car
    suitcase suitcase luggage travel
    suitcase.rolling luggage trip
    map map route
    signpost.right signpost direction
    location location place arrow
    mappin.and.ellipse destination place
    beach.umbrella beach holiday sun
    mountain.2 mountains hike
    tent tent camping
    building house building city
    building.2.crop.circle city buildings
    camera camera photo
    binoculars binoculars view
    ticket ticket event
    """

  private static let nature = """
    leaf leaf plant green
    tree tree nature
    camera.macro flower macro spring
    sun.max sun day weather
    moon moon night
    moon.stars night moon stars
    cloud cloud weather
    cloud.sun partly cloudy weather
    cloud.rain rain weather
    cloud.bolt storm thunder weather
    snowflake snow winter cold
    wind wind weather
    drop drop water
    humidity humidity water
    thermometer.medium temperature thermometer
    umbrella umbrella rain
    rainbow rainbow color
    globe.americas earth world americas
    globe.europe.africa earth world europe africa
    ladybug ladybug insect bug
    bird bird animal
    tortoise tortoise slow animal
    hare hare fast animal
    """

  private static let health = """
    cross.case first aid medicine
    pills pills medicine
    syringe syringe vaccine
    stethoscope doctor stethoscope
    heart.text.square health record heart
    waveform.path.ecg pulse heart rate
    lungs lungs breath
    figure.walk walk steps
    figure.run run sport
    figure.hiking hike walk
    figure.pool.swim swim sport
    figure.yoga yoga stretch
    figure.mind.and.body meditation calm
    figure.strengthtraining.traditional strength training gym
    dumbbell dumbbell gym weights
    sportscourt court field sport
    soccerball soccer football ball
    basketball basketball ball
    tennis.racket tennis racket
    skateboard skateboard ride
    zzz sleep rest
    bandage bandage injury
    """

  private static let media = """
    music.note music note song
    music.note.list playlist music songs
    headphones headphones listen podcast
    mic microphone record podcast
    guitars guitar music
    pianokeys piano keys music
    film film movie
    movieclapper film scene movie
    play.rectangle video play
    tv television show
    photo photo picture image
    photo.on.rectangle photos pictures album
    paintbrush.pointed brush art
    theatermasks theater drama
    gamecontroller game controller play
    dice dice game chance
    teddybear teddy bear toy child
    hifispeaker speaker sound
    radio radio listen
    waveform sound wave audio
    """

  private static let devices = """
    desktopcomputer computer desktop
    laptopcomputer laptop computer
    candybarphone mobile phone
    keyboard keyboard type
    printer printer paper
    externaldrive drive storage disk
    server.rack server hosting
    cpu chip processor
    memorychip memory chip
    wifi wireless network
    antenna.radiowaves.left.and.right antenna signal radio
    terminal terminal console command
    chevron.left.forwardslash.chevron.right code programming
    curlybraces braces code
    ant bug insect software
    link link chain web
    network network internet
    cloud.fill cloud storage online
    qrcode code scan
    lock.shield security shield
    """

  private static let money = """
    creditcard card credit payment
    banknote money cash bill
    dollarsign.circle dollar money
    eurosign.circle euro money
    wallet.bifold wallet money
    cart cart shopping
    bag bag shopping
    basket basket groceries
    storefront shop store
    shippingbox box package delivery
    truck.box truck delivery
    receipt receipt bill
    barcode barcode product
    giftcard gift card
    tshirt shirt clothes
    shoe shoe clothes
    eyeglasses glasses look
    crown crown premium
    """

  private static let marks = """
    circle circle shape
    square square shape
    triangle triangle shape
    diamond diamond shape
    hexagon hexagon shape
    seal seal shape badge
    shield shield protect
    cube cube box
    circle.grid.2x2 dots grid
    square.grid.2x2 grid squares
    infinity infinity endless
    plus plus add
    asterisk asterisk star
    arrow.right arrow next
    arrow.triangle.2.circlepath cycle repeat sync
    smallcircle.filled.circle record dot target
    eye eye view
    magnifyingglass search find
    """
}

/// Words are found by how they begin, as people type them.
nonisolated enum IconWords {
  static func contains(_ start: String, in words: String) -> Bool { words.hasPrefix(start) || words.contains(" " + start) }
}
