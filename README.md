<p align="center">
  <img src="assets/icons/RoundedIcon.png" width="150" height="150" alt="TrackStar icon">
</p>

<div align="center">
    <h1>TrackStar</h1>
  
  **Guess the release year. Build the timeline.**<br>
  An open-source music game for iPhone and iPad, inspired by Hitster.

  
   [![Stars](https://img.shields.io/github/stars/BennoCrafter/TrackStar?style=social)](https://github.com/BennoCrafter/TrackStar)
   [![Forks](https://img.shields.io/github/forks/BennoCrafter/TrackStar?style=social)](https://github.com/BennoCrafter/TrackStar)
   [![Open Issues](https://img.shields.io/github/issues/BennoCrafter/TrackStar)](https://github.com/BennoCrafter/TrackStar/issues)
   [![Last Updated](https://img.shields.io/github/last-commit/BennoCrafter/TrackStar)](https://github.com/BennoCrafter/TrackStar/commits/main)
   [![Discord](https://img.shields.io/discord/1363885525991165984)](https://discord.gg/JNu7qXGpzV)
</div>


<p align="center">
  <img src="assets/screenshots/app/hero.png" width="760" alt="TrackStar: seating the players, the home screen and Higher or Lower">
</p>

## The games

| | |
|---|---|
| <img src="assets/screenshots/app/classic.png" alt="A card dropped into a gap in Clara's timeline"><br>**TrackStar Classic**: drag the song into your timeline, lock it in, and hope nobody challenges you. 2–8 players | <img src="assets/screenshots/app/quickdraw.png" alt="Four buzzers around a mystery song"><br>**Quick Draw**: a buzzer race, one snippet at a time. 3–6 players, also online over Game Center |
| <img src="assets/screenshots/app/jam.png" alt="A record on stage under three spotlights"><br>**Jam Session**: everyone together on one timeline. Each spotlight is a life. 2–10 players | <img src="assets/screenshots/app/yearbet.png" alt="Bets pinned to a radio dial"><br>**Year Bet**: pin your bet on the exact year. 2–8 players |

**Higher or Lower** is for playing solo, with a Daily Mix that's the same for everyone. In the **Card Game** you scan printed cards and the phone plays the song.

<img src="assets/screenshots/cards.png" alt="Printed cards: QR codes on the front, artist, year and title on the back">

## Features

*   **Song packs:** Download packs by decade, hits or artist, or build one from your Apple Music songs and playlists.
*   **Printed cards:** Print the cards of any pack, or use the original German Hitster cards.
*   **Wild Tracks:** About every sixth song shakes up Classic and Quick Draw.
*   **Apple Music:** Plays the songs. Full songs need a subscription.
*   **Spotify:** Works with Spotify Premium once a Spotify client ID is set in `SpotifyAccount.clientID`.
*   **English and German.**

## Creating Custom Datasets

TrackStar allows you to use custom song datasets. A Python script, `generate.py` in the `backend` directory, is provided to help you generate these datasets.

```bash
cd backend
pip install -r requirements.txt

# optional: turn a raw source into a songs.json with a parser script (see parsers/)
python parsers/hitster_csv.py -o songs.json

# build datasets/<name>/ with info.json, songs.json, README.md and a printable cards.pdf
python generate.py build songs.json --name my-songs --display-name "My Songs"
```

`songs.json` is a list of `{"id", "title", "artist", "year"?, "album"?}` objects. `cards.pdf` prints duplex (flip on long edge): QR fronts, song backs colored per 5-year period. See [backend/README.md](backend/README.md) for how it works.

If you've created a custom dataset that you think would be valuable for other players, consider contributing it to the official repository:

- Create a pull request with:
   - A clear description of your dataset (genre, time period, theme etc.)
   - Any special notes about the dataset


## Installation

### Prerequisites

*   Xcode (latest version recommended)
*   Swift (6.0 or higher)
*   A macOS environment for development

### Steps

1.  Clone the repository:

    ```bash
    git clone https://github.com/BennoCrafter/TrackStar.git
    cd TrackStar
    ```

2.  Open the project in Xcode:

    ```bash
    open TrackStar.xcodeproj
    ```

3.  Build and run the project on your desired device.

## Contributing

This project is open to contributions.

## License

This project is licensed under the Mozilla Public License 2.0 - see the [LICENSE](LICENSE) file for details.
