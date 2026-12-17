Mousecape
===

A free cursor manager for Mac OS 10.8+ built using private, nonintrusive CoreGraphics APIs.

![](https://github.com/alexzielenski/Mousecape/raw/master/screenshot.png)

## How it works

Mousecape works by calling the API calls that Apple uses to initialize the system cursors in the system and it registers a daemon that will automatically apply the cursor on login and when cursors get unregistered.

It is unintrusive and works in the background. You just need to open the app, click **Mousecape --> Install Helper Tool**, apply your cursor and you're done!

## Where do I get cursors?

A pack of cursors in Mousecape is called a cape, each cape contains a multiple scales of representations of many cursors. For example, the Arrow cursor can have 1x, 2x, 5x, and 10x representations while the Wait cursor can have 1x, and 2x. 

There is an example cape file included in this Git Repo located [here for download](https://github.com/alexzielenski/Mousecape/blob/master/Mousecape/com.maxrudberg.svanslosbluehazard.cape). It is a remake of [Max Rudberg's](http://maxrudberg.com/) loved Svanslös cursors generously crafted by Max for us to use. Simply double click the cape file with Mousecape on your system and it will be imported into your library.

## How can I create my own cape?

Press &#8984;N, then drop an image onto the arrow, or choose one in the inspector. Mousecape works out the size and resolution for you. Click the enlarged image to mark the spot that clicks. The overview lists every cursor macOS has; drop an image on any of them to replace it. Anything you leave alone keeps its macOS look. Press &#8984;&#8617; to save and apply.

## Can I use Windows cursors?

Yes. Drop an `.ani` or `.cur` file on the window or on the cursor it should replace. Click the preview to set the spot that clicks, then press Apply. Files of the same cursor in several sizes can be dropped together.

Drop several files, or a whole folder, to import them at once. Put them all in one cape, where each is matched to a cursor type by its file name, or make a separate cape of each. A single file can also be used for every cursor.

## Where can I find more cursors?

Choose Explore in the sidebar to browse [Cursors-4U](https://www.cursors-4u.com) inside Mousecape. Open a cursor or set and press Install to add it to your capes.

## Can I draw my own?

Choose Draw in the sidebar for a cursor editor with layers, animation frames and pixel or smooth brushes. Start blank, from an image, or from a macOS cursor, and press Use Cursor to add it to a cape.

## What else can it do?

Settings has a menu bar switcher, separate capes for Light and Dark Mode, cursor shadows, left-handed cursors and automatic updates. Finder shows previews of `.cape`, `.ani` and `.cur` files.

## How do animated cursors work?

Drop an animated GIF, several images (one per frame), or one image with all of the frames stacked on top of each other vertically. You can adjust the number of frames and their duration in the inspector. Capes keep up to 512 frames. macOS plays 24 by itself; Mousecape plays longer animations in full while it is open, or all the time with "Run in the background" turned on in Settings.

## How do I build it?

Open `Mousecape/Mousecape.xcodeproj` in Xcode 26 or later and run the Mousecape scheme. It requires macOS 26.

## How can I say thanks?

Tell your friends.

## Where can I get a copy of this sweet tool?

Download the disk image from the [latest release](https://github.com/SkillzNoLogic/Mousecape-modern/releases/latest) and drag Mousecape to Applications. It needs macOS 26 and updates itself.

The app isn't notarized by Apple, so macOS blocks it the first time. Try to open it once, then go to System Settings > Privacy & Security and click Open Anyway.

This is a modernized version of [Alex Zielenski's Mousecape](https://github.com/alexzielenski/Mousecape), whose releases are [over there](https://github.com/alexzielenski/Mousecape/releases).

## There's now the beginning of a wiki

Look for the wiki symbol in the toolbar here on this GitHub page or through here [wiki section](https://github.com/alexzielenski/Mousecape/wiki)

## LICENSE

I worked very hard researching the private methods used in Mousecape and creating this app. Please respect me and my work by not using any of the information provided here for commercial purposes.

Copyright (c) 2013-2014, Alex Zielenski
All rights reserved.

Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

* Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.
* Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.
* Any redistribution, use, or modification is done solely for personal benefit and not for any commercial purpose or for monetary gain

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.

