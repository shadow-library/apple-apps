import Foundation

/// Common emoji by group, each with English words to find it by. Any other emoji can still be typed or pasted.
nonisolated enum EmojiCatalog {
  struct Emoji: Identifiable, Sendable {
    let text: String
    let words: String

    var id: String { text }
  }

  struct Group: Identifiable, Sendable {
    let id: String
    let title: LocalizedStringResource
    let emoji: [Emoji]
  }

  static let groups: [Group] = [
    group("smileys", LocalizedStringResource("Smileys and people", table: "Workspace"), smileys),
    group("nature", LocalizedStringResource("Animals and nature", table: "Workspace"), nature),
    group("food", LocalizedStringResource("Food and drink", table: "Workspace"), food),
    group("activities", LocalizedStringResource("Activities", table: "Workspace"), activities),
    group("travel", LocalizedStringResource("Travel and places", table: "Workspace"), travel),
    group("objects", LocalizedStringResource("Objects", table: "Workspace"), objects),
    group("symbols", LocalizedStringResource("Symbols and flags", table: "Workspace"), symbols),
  ]

  static func matching(_ text: String) -> [Emoji] {
    let words = text.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
    guard !words.isEmpty else { return [] }
    return groups.flatMap(\.emoji).filter { emoji in words.allSatisfy { IconWords.contains($0, in: emoji.words) } }
  }

  /// The first emoji in something typed or pasted; a digit or a letter is none, though some of them can become one.
  static func emoji(in text: String) -> String? {
    text.first { character in
      guard let first = character.unicodeScalars.first else { return false }
      if first.properties.isEmojiPresentation { return true }
      return first.properties.isEmoji && character.unicodeScalars.contains { $0.value == 0xFE0F || $0.properties.isEmojiModifier || $0.value == 0x200D }
    }
    .map(String.init)
  }

  private static func group(_ id: String, _ title: LocalizedStringResource, _ lines: String) -> Group {
    Group(
      id: id, title: title,
      emoji: lines.split(separator: "\n").compactMap { line in
        let parts = line.split(separator: " ", maxSplits: 1)
        return parts.count == 2 ? Emoji(text: String(parts[0]), words: String(parts[1])) : nil
      })
  }

  private static let smileys = """
    😀 grinning happy smile face
    😄 smile happy joy laugh
    😁 grin beaming happy
    😂 tears of joy laugh funny
    🙂 slight smile face
    😉 wink face
    😊 blush smile happy
    😇 angel halo innocent
    😍 heart eyes love
    🥰 hearts love adore
    😘 kiss love
    😋 yum tasty delicious
    😎 cool sunglasses
    🤓 nerd glasses study
    🧐 monocle curious inspect
    🤔 thinking wonder question
    🤨 eyebrow doubt
    😐 neutral face
    🙄 eye roll
    😏 smirk
    😌 relieved calm
    😴 sleeping tired zzz
    🥱 yawn tired
    😷 mask sick
    🤒 sick fever ill
    🤕 hurt bandage
    🤯 mind blown exploding
    🥳 party celebrate birthday
    🤩 star struck wow
    😮 surprised wow open mouth
    😢 cry sad tear
    😭 sob cry sad
    😤 triumph steam
    😠 angry mad
    😱 scream fear shock
    😅 sweat relief
    🤗 hug happy
    🤫 quiet shush secret
    🫡 salute yes
    🤖 robot bot machine
    👻 ghost halloween
    👽 alien space
    💀 skull dead
    💩 poop
    👋 wave hello bye hand
    👍 thumbs up yes good
    👎 thumbs down no bad
    👏 clap applause
    🙌 raised hands praise
    🙏 thanks pray hope
    🤝 handshake deal agree
    💪 muscle strong strength
    👉 point right hand
    👆 point up hand
    ✌️ peace victory hand
    🤞 fingers crossed luck
    👌 ok hand
    ✍️ writing hand write
    👀 eyes look see
    🧠 brain mind think
    👶 baby child
    🧒 child kid
    👩 woman
    👨 man
    🧑 person adult
    👵 grandmother old woman
    👴 grandfather old man
    👪 family parents
    🧑‍💻 developer computer programmer
    🧑‍🎓 student graduate
    🧑‍🏫 teacher school
    🧑‍🍳 cook chef
    🧑‍🎨 artist painter
    🧑‍🔬 scientist lab
    🧑‍🚀 astronaut space
    🧑‍🌾 farmer garden
    🧑‍🔧 mechanic repair
    🧑‍⚕️ doctor nurse health
    🧘 yoga meditation calm
    🏃 run runner sport
    🚶 walk pedestrian
    💃 dance woman
    👥 people group team
    👤 person profile user
    🗣️ speak talk head
    """

  private static let nature = """
    🐶 dog pet puppy
    🐱 cat pet kitten
    🐭 mouse animal
    🐹 hamster pet
    🐰 rabbit bunny
    🦊 fox animal
    🐻 bear animal
    🐼 panda animal
    🐨 koala animal
    🐯 tiger animal
    🦁 lion animal
    🐮 cow animal
    🐷 pig animal
    🐸 frog animal
    🐵 monkey animal
    🐔 chicken hen
    🐧 penguin bird
    🐦 bird animal
    🦆 duck bird
    🦉 owl bird night
    🦅 eagle bird
    🐺 wolf animal
    🐴 horse animal
    🦄 unicorn magic
    🐝 bee honey insect
    🐛 bug caterpillar insect
    🦋 butterfly insect
    🐌 snail slow
    🐞 ladybug insect
    🐢 turtle slow
    🐍 snake animal
    🦎 lizard animal
    🐙 octopus sea
    🐠 fish tropical sea
    🐬 dolphin sea
    🐳 whale sea
    🦈 shark sea
    🐘 elephant animal
    🦒 giraffe animal
    🐾 paw pet animal
    🌱 seedling plant grow
    🌿 herb plant leaf
    🍀 clover luck
    🍃 leaves wind
    🍂 autumn leaves fall
    🍁 maple leaf autumn
    🌵 cactus desert
    🌴 palm tree beach
    🌳 tree nature
    🌲 evergreen tree forest
    🪴 potted plant house
    🌸 cherry blossom flower spring
    🌹 rose flower
    🌻 sunflower flower
    🌼 blossom flower daisy
    🌷 tulip flower
    💐 bouquet flowers
    🍄 mushroom
    🌍 earth world europe africa
    🌎 earth world americas
    🌏 earth world asia
    🌙 moon night crescent
    🌕 full moon
    ☀️ sun sunny day weather
    ⛅️ partly cloudy weather
    ☁️ cloud weather
    🌧️ rain weather
    ⛈️ thunderstorm weather
    ❄️ snowflake winter cold
    ⛄️ snowman winter
    🌈 rainbow
    ⭐️ star favorite
    🌟 glowing star
    ✨ sparkles new magic
    ⚡️ lightning bolt energy
    🔥 fire hot flame
    💧 water drop
    🌊 wave sea ocean water
    💨 wind dash fast
    """

  private static let food = """
    🍎 apple red fruit
    🍐 pear fruit
    🍊 orange tangerine fruit
    🍋 lemon fruit
    🍌 banana fruit
    🍉 watermelon fruit
    🍇 grapes fruit
    🍓 strawberry fruit
    🫐 blueberries fruit
    🍒 cherries fruit
    🍑 peach fruit
    🥭 mango fruit
    🍍 pineapple fruit
    🥥 coconut
    🥝 kiwi fruit
    🍅 tomato vegetable
    🥑 avocado
    🥦 broccoli vegetable
    🥕 carrot vegetable
    🌽 corn vegetable
    🌶️ pepper chili hot
    🥔 potato
    🧄 garlic
    🧅 onion
    🥐 croissant breakfast
    🍞 bread
    🥖 baguette bread
    🥨 pretzel
    🧀 cheese
    🥚 egg
    🍳 cooking egg pan breakfast
    🥞 pancakes breakfast
    🥓 bacon
    🍔 burger hamburger
    🍟 fries
    🍕 pizza
    🌭 hot dog
    🥪 sandwich
    🌮 taco
    🌯 burrito wrap
    🥗 salad healthy
    🍝 pasta spaghetti
    🍜 noodles ramen soup
    🍲 stew pot soup
    🍛 curry rice
    🍣 sushi
    🍱 bento box
    🍚 rice
    🥟 dumpling
    🍦 ice cream
    🍩 donut
    🍪 cookie
    🎂 birthday cake
    🍰 cake slice
    🧁 cupcake
    🍫 chocolate
    🍬 candy sweet
    🍯 honey
    🍼 baby bottle milk
    🥛 milk glass
    ☕️ coffee tea hot
    🫖 teapot tea
    🍵 green tea
    🧃 juice box
    🥤 soda cup drink
    🍺 beer
    🍷 wine glass
    🍸 cocktail
    🥂 cheers champagne toast
    🧂 salt
    🍴 fork knife eat
    🍽️ plate dinner meal restaurant
    🥣 bowl breakfast cereal
    """

  private static let activities = """
    ⚽️ soccer football ball
    🏀 basketball ball
    🏈 american football
    ⚾️ baseball
    🎾 tennis
    🏐 volleyball
    🏉 rugby
    🎱 billiards pool
    🏓 table tennis ping pong
    🏸 badminton
    🥊 boxing
    🥋 martial arts judo
    ⛳️ golf
    🏹 archery bow
    🎣 fishing
    ⛷️ ski winter
    🏂 snowboard
    🏋️ weights gym lift
    🚴 cycling bike
    🏊 swimming swim
    🧗 climbing
    🏆 trophy win award
    🥇 gold medal first
    🏅 medal award
    🎯 target goal dart
    🎮 video game controller
    🕹️ joystick game
    🎲 dice game board
    ♟️ chess pawn strategy
    🧩 puzzle piece
    🎨 art palette paint
    🎭 theater drama masks
    🎬 film clapper movie
    🎤 microphone sing
    🎧 headphones music listen
    🎵 music note song
    🎹 piano keyboard music
    🥁 drum music
    🎸 guitar music
    🎻 violin music
    🎺 trumpet music
    🎟️ ticket event
    🎪 circus tent
    🎉 party popper celebrate
    🎊 confetti celebrate
    🎈 balloon party
    🎁 gift present
    🎄 christmas tree
    🎃 pumpkin halloween
    🪅 pinata party
    🧵 thread sewing
    🧶 yarn knitting
    🪁 kite
    """

  private static let travel = """
    🚗 car drive
    🚕 taxi
    🚌 bus
    🚓 police car
    🚑 ambulance
    🚒 fire engine
    🚚 truck delivery
    🚜 tractor farm
    🏍️ motorcycle
    🛵 scooter
    🚲 bicycle bike
    🛴 kick scooter
    🚆 train
    🚄 fast train
    🚇 metro subway
    🚊 tram
    ✈️ airplane flight travel
    🛫 departure flight
    🛬 arrival landing
    🚀 rocket launch space
    🛸 ufo space
    🚁 helicopter
    ⛵️ sailboat sea
    🚢 ship cruise
    ⚓️ anchor sea
    🚦 traffic light
    🗺️ map world
    🧭 compass direction
    📍 pin location place
    🏔️ mountain snow
    ⛰️ mountain
    🏕️ camping tent
    🏖️ beach holiday
    🏝️ island beach
    🏜️ desert
    🌋 volcano
    🏠 house home
    🏡 house garden home
    🏢 office building
    🏥 hospital
    🏦 bank money
    🏨 hotel
    🏫 school
    🏪 store shop
    🏭 factory
    🏛️ museum government classical
    🏰 castle
    ⛪️ church
    🕌 mosque
    🕍 synagogue
    🛕 temple
    🗼 tower
    🗽 statue of liberty
    🌉 bridge night
    🌆 city sunset
    🌃 city night
    🎡 ferris wheel
    🏟️ stadium
    🧳 luggage suitcase travel
    ⛺️ tent camp
    """

  private static let objects = """
    📄 page document
    📃 page curl document
    📑 tabs document bookmark
    📝 memo note write
    📓 notebook
    📔 notebook decorated journal
    📕 red book
    📗 green book
    📘 blue book
    📙 orange book
    📚 books library read
    📖 open book read
    🔖 bookmark
    📰 newspaper news
    🗞️ newspaper rolled
    📁 folder files
    📂 open folder files
    🗂️ dividers index files
    🗃️ card box files
    🗄️ cabinet files archive
    📋 clipboard list
    📅 calendar date
    📆 calendar tear off date
    🗓️ calendar spiral plan
    📇 card index contacts
    📊 bar chart statistics
    📈 chart up growth
    📉 chart down
    📌 pushpin pin
    📎 paperclip attachment
    🖇️ paperclips linked
    📏 ruler straight measure
    📐 ruler triangle measure
    ✂️ scissors cut
    🖊️ pen write
    🖋️ fountain pen write
    ✏️ pencil write
    🖍️ crayon draw
    🔍 magnifying glass search
    🔒 lock secure private
    🔓 unlock open
    🔑 key access
    🔨 hammer build
    🛠️ tools repair build
    🔧 wrench tool
    ⚙️ gear settings
    🧰 toolbox
    🧲 magnet
    ⚖️ scales law balance
    🔬 microscope science
    🔭 telescope space
    🧪 test tube chemistry science
    🧬 dna biology
    💊 pill medicine
    💉 syringe vaccine
    🩺 stethoscope doctor
    💡 idea light bulb
    🔦 flashlight
    🕯️ candle
    💻 laptop computer
    🖥️ desktop computer
    ⌨️ keyboard
    🖨️ printer
    📱 phone mobile
    ☎️ telephone
    📷 camera photo
    🎥 movie camera video
    📺 television
    📻 radio
    🎙️ studio microphone podcast
    ⏰ alarm clock
    ⏱️ stopwatch timer
    ⌛️ hourglass time
    🔋 battery
    🔌 plug power
    💾 floppy disk save
    💿 disc cd
    🗑️ trash bin waste
    💰 money bag
    💵 dollar cash money
    💶 euro cash money
    💳 credit card payment
    🧾 receipt bill
    💎 gem diamond
    🛒 shopping cart
    🛍️ shopping bags
    📦 package box delivery
    ✉️ envelope mail letter
    📧 email mail
    📬 mailbox
    📣 megaphone announce
    🔔 bell reminder
    🛏️ bed sleep
    🛋️ sofa couch
    🚪 door
    🪑 chair
    🛁 bathtub
    🧹 broom clean
    🧺 laundry basket
    🧼 soap clean
    👕 shirt clothes
    👖 jeans clothes
    👗 dress clothes
    👟 sneaker shoe
    🧢 cap hat
    🎒 backpack school
    👓 glasses
    🕶️ sunglasses
    👑 crown king queen
    💍 ring wedding
    🎓 graduation cap study
    🏷️ tag label price
    🧸 teddy bear toy
    🪄 magic wand
    🔮 crystal ball future
    """

  private static let symbols = """
    ❤️ red heart love
    🧡 orange heart
    💛 yellow heart
    💚 green heart
    💙 blue heart
    💜 purple heart
    🖤 black heart
    🤍 white heart
    🤎 brown heart
    💔 broken heart
    ✅ check done yes
    ☑️ checkbox done
    ✔️ check mark done
    ❌ cross no wrong
    ❓ question
    ❗️ exclamation important
    ‼️ double exclamation important
    ⚠️ warning caution
    🚫 forbidden no
    ⛔️ no entry stop
    🛑 stop sign
    💯 hundred perfect score
    🔴 red circle
    🟠 orange circle
    🟡 yellow circle
    🟢 green circle
    🔵 blue circle
    🟣 purple circle
    🟤 brown circle
    ⚫️ black circle
    ⚪️ white circle
    🟥 red square
    🟧 orange square
    🟨 yellow square
    🟩 green square
    🟦 blue square
    🟪 purple square
    🔶 orange diamond
    🔷 blue diamond
    ➕ plus add
    ➖ minus
    ➗ divide
    ✖️ multiply times
    ♾️ infinity endless
    ♻️ recycle
    🔄 refresh repeat sync
    ▶️ play start
    ⏸️ pause
    ⏩ fast forward
    🔗 link chain
    🔢 numbers
    🔤 letters alphabet
    🆕 new
    🆗 ok
    💬 speech bubble chat
    💭 thought bubble think
    💤 sleep zzz
    🏁 checkered flag finish
    🚩 red flag
    🏳️ white flag
    🏳️‍🌈 rainbow flag pride
    🏴 black flag
    🇪🇺 flag europe
    🇬🇧 flag united kingdom britain
    🇺🇸 flag united states america
    🇨🇦 flag canada
    🇩🇪 flag germany
    🇫🇷 flag france
    🇮🇹 flag italy
    🇪🇸 flag spain
    🇵🇹 flag portugal
    🇳🇱 flag netherlands
    🇧🇪 flag belgium
    🇨🇭 flag switzerland
    🇦🇹 flag austria
    🇸🇪 flag sweden
    🇳🇴 flag norway
    🇩🇰 flag denmark
    🇫🇮 flag finland
    🇮🇪 flag ireland
    🇵🇱 flag poland
    🇷🇴 flag romania
    🇬🇷 flag greece
    🇹🇷 flag turkey
    🇺🇦 flag ukraine
    🇯🇵 flag japan
    🇰🇷 flag south korea
    🇨🇳 flag china
    🇮🇳 flag india
    🇦🇺 flag australia
    🇳🇿 flag new zealand
    🇧🇷 flag brazil
    🇲🇽 flag mexico
    🇦🇷 flag argentina
    🇿🇦 flag south africa
    """
}
