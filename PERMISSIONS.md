# k-ID permissions

The capabilities a game can declare. Pass each capability your app uses as a `PermissionName` in the
`permissions` of `KidDeclare` on `KidCoreProvider`; k-ID turns the declared set into your permission set.
Descriptions are the parent-facing copy shown to trusted adults.

49 permissions across 6 groups.

## Social

| `PermissionName` | ID (`name`) | Name | Description |
| --- | --- | --- | --- |
| `PermissionName.multiplayer` | `multiplayer` | Online Multiplayer | Your child can interact with one or more other users online. |
| `PermissionName.leaderboardAndRankings` | `leaderboard-and-rankings` | Leaderboard and Rankings | Your child can participate in competitive leaderboards, where their username and profile picture may be visible to others. |
| `PermissionName.joinGroups` | `join-groups` | Join Groups | Your child can join and interact with persistent user groups, such as guilds or clans, within the app. |
| `PermissionName.publicProfile` | `public-profile` | Public Profile | Your child can create a public profile that is visible to others, which may include personal information. |
| `PermissionName.customAvatar` | `custom-avatar` | Custom Avatar | Your child can create an avatar in the app to represent themselves to others. |
| `PermissionName.customUsername` | `custom-username` | Custom Username | Your child can create a unique username visible to others. |
| `PermissionName.textChatPrivate` | `text-chat-private` | Text Chat (Private) | Your child can communicate freely with others through direct messages. |
| `PermissionName.textChatPublic` | `text-chat-public` | Text Chat (Public) | Your child can engage in 1-to-many free-form communications with other users. |
| `PermissionName.voiceChat` | `voice-chat` | Voice Chat | Your child can talk to others using their voice. |
| `PermissionName.videoChat` | `video-chat` | Video Chat | Your child can have video conversations with others. |
| `PermissionName.onlineStatus` | `online-status` | Online Status | Others will be able to see when your child is online. |
| `PermissionName.publicFriendList` | `public-friend-list` | Public Friend List | Your child's list of friends will be visible to others. |
| `PermissionName.sendAcceptFriendRequests` | `send-accept-friend-requests` | Send Accept Friend Requests | Your child can send and accept friend requests from others. |
| `PermissionName.linkToThirdPartyChat` | `link-to-third-party-chat` | Link to Third Party Chat | Your child can access and use an external chat app to communicate outside of the app. |
| `PermissionName.virtualEvents` | `virtual-events` | Virtual Events | Your child can join special limited-time online activities hosted within the virtual experience. |
| `PermissionName.shareToSocialMedia` | `share-to-social-media` | Share to Social Media | Your child can share content to social media. |

## Marketing

| `PermissionName` | ID (`name`) | Name | Description |
| --- | --- | --- | --- |
| `PermissionName.personalizedRecommendations` | `personalized-recommendations` | Personalized Recommendations | Your child can receive personalized content and recommendations based on their profile. |
| `PermissionName.targetedAds` | `targeted-ads` | Targeted Ads | Your child will see ads within the app and on other platforms that are tailored to their interests. |
| `PermissionName.profiling` | `profiling` | Profiling | Your child's activity will be analyzed to predict their behavior and preferences. |
| `PermissionName.pushNotifications` | `push-notifications` | Push Notifications | Your child will receive notifications on their device from the app, even when the app is not actively in use. |
| `PermissionName.directMarketing` | `direct-marketing` | Direct Marketing | Your child may provide their contact information to the publisher to receive marketing communications. |
| `PermissionName.forums` | `forums` | Forums | Your child can join forums where posts will be visible outside of the app. |
| `PermissionName.restrictedAdvertisingContent` | `restricted-advertising-content` | Restricted Advertising Content | Your child may see advertising content that does not meet the heightened content standards for minors. |

## Commerce

| `PermissionName` | ID (`name`) | Name | Description |
| --- | --- | --- | --- |
| `PermissionName.inGamePurchases` | `in-game-purchases` | In-App Purchases | Your child can use real money to buy items or content within the app. |
| `PermissionName.lootBoxesPaidCosmeticOnly` | `loot-boxes-paid-cosmetic-only` | Loot Boxes Paid Cosmetic Only | Your child can purchase items that provide randomized cosmetic rewards such as outfits or skins. |
| `PermissionName.lootBoxesPaidGameplayImpacting` | `loot-boxes-paid-gameplay-impacting` | Loot Boxes Paid Usage Impacting | Your child can spend money to buy randomized items that can affect how the app is used, such as better equipment or abilities. |
| `PermissionName.lootBoxesKompuGacha` | `loot-boxes-kompu-gacha` | Loot Boxes Kompu Gacha | Your child can participate in Kompu Gacha. |
| `PermissionName.lootBoxesPaidOpenLoop` | `loot-boxes-paid-open-loop` | Loot Boxes Paid Open Loop | Your child can spend real money to receive randomized in-app rewards, which can then be exchanged for real money. |
| `PermissionName.sendGifts` | `send-gifts` | Send Gifts | Your child can send and receive in-app items to and from others as gifts. |
| `PermissionName.simulatedGambling` | `simulated-gambling` | Simulated Gambling | Your child can encounter mechanics that simulate the experience of gambling, such as chips, dice, or slot machines. |
| `PermissionName.virtualPropertyOwnership` | `virtual-property-ownership` | Virtual Property Ownership | Your child can sell or trade virtual items to others for real-world money or other valuable digital assets. |

## Create content / share data

| `PermissionName` | ID (`name`) | Name | Description |
| --- | --- | --- | --- |
| `PermissionName.cameraAccess` | `camera-access` | Camera Access | Your child can allow access to their device's camera. |
| `PermissionName.shareGameClipsScreenshots` | `share-game-clips-screenshots` | Share App Clips Screenshots | Your child can share their recorded app clips and screenshots with others. |
| `PermissionName.photoVideoSharing` | `photo-video-sharing` | Photo Video Sharing | Your child can upload and share photos or videos with others. |
| `PermissionName.realTimeLocationSharing` | `real-time-location-sharing` | Precise Location Sharing | Your child can share their precise location, such as street level or even specific coordinates, with others. |
| `PermissionName.mods` | `mods` | User-Generated Content | Your child can create and share custom content, and see custom content shared by others. |
| `PermissionName.gameplayStreaming` | `gameplay-streaming` | Streaming | Your child's app usage can be broadcast live for others to watch. |
| `PermissionName.gameplayRecording` | `gameplay-recording` | Recording | Your child can record their app usage sessions and upload them online. |
| `PermissionName.linkToThirdPartyStreamingApp` | `link-to-third-party-streaming-app` | Link to Third-Party Streaming App | Your child can connect their app account to an external streaming platform. |

## AI

| `PermissionName` | ID (`name`) | Name | Description |
| --- | --- | --- | --- |
| `PermissionName.aiChat` | `ai-chat` | AI Chat | Your child can freely communicate with a feature that uses generative AI, such as for interactivity or support functions. |
| `PermissionName.aiVoiceMode` | `ai-voice-mode` | AI Voice Mode | Your child can interact with an AI using their voice in real-time conversations. |
| `PermissionName.aiMemory` | `ai-memory` | AI Memory | Your child's preferences and interactions with an AI will be retained and used to create a profile of their experience over time. |
| `PermissionName.aiMediaGeneration` | `ai-media-generation` | AI Media Generation | Your child can interact with an AI that may generate images, and/or video based on the child's prompt. |
| `PermissionName.aiModelTraining` | `ai-model-training` | AI Model Training | Your child's information and inputs will be used to train an AI model. |
| `PermissionName.aiCompanionChatbot` | `ai-companion-chatbot` | AI Companion Chatbot | Your child can interact with AI characters or companions that mimic human interaction through personalized content. |
| `PermissionName.aiMediaUpload` | `ai-media-upload` | AI Media Upload | Your child can provide an image, video, or other media as part of their interactions with AI. |

## Advanced

| `PermissionName` | ID (`name`) | Name | Description |
| --- | --- | --- | --- |
| `PermissionName.augmentedReality` | `augmented-reality` | Augmented Reality | Your child can use features that blend the virtual world with their real environment using the device's camera. |
| `PermissionName.matureLanguage` | `mature-language` | Mature Language | Your child may encounter mature content in the app. (This does not cover interactions with other users.) |
| `PermissionName.motionData` | `motion-data` | Motion Data | Your child's device can upload motion data, such as movement and physical activity, to the app. |
