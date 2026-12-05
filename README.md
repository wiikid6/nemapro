This is a vibecoded AI simulation of the C. Elegans OpenWorm Project that runs on CP/M and tested on Kaypro systems

This was adapted from the Nanotode project: https://github.com/nategri/nanotode

What it simulates: the full connectome from the project (299 neurons, 98 muscle cells, 3,683 synapses), run by the same rules as its C code. Nothing about the movement is scripted:

Steering: the difference between left and right muscle tension turns the head.
Speed: total body muscle tension sets how fast it crawls.
Reversing: it backs up when its backward-driving motor neurons pass the 19% threshold the project used for its robot.
Senses: it gets the "food" signal while crawling, and the nose-touch signal when a rock is right ahead.

Its turns, wall-following and spontaneous reversals come from the network.

On screen: rocks are solid inverse-video blocks and the worm is @ooooooooo. The bottom line shows the tick count, forward or reverse, which sense is active, and each motor neuron firing live.

The keys are Q quit, N new field, T touch the nose, + and − for speed, and Space to pause.

To run it: copy NEMAPRO.COM over and type NEMAPRO.

To build it from source on the Kaypro, use the ASM and LOAD programs that come with CP/M:
```
A>ASM NEMAPRO
```
```
A>LOAD NEMAPRO
```
```
A>NEMAPRO
```
The source uses only the original 8080 instructions, which the Kaypro's Z80 runs natively. It uses 28 KB of memory.
