// Retroglow.StandIn <lines-file> <heard-file> [last words]
//
// Says the lines of <lines-file>. Then, given last words, says them on standard error and
// fails, as an engine that can't go on does. Otherwise keeps everything it is told, byte for
// byte, in <heard-file> until its input ends, as the engine's does when the window closes.
using var output = Console.OpenStandardOutput();
output.Write(File.ReadAllBytes(args[0]));
output.Flush();
if (args.Length > 2)
{
    Console.Error.Write(args[2] + "\n");
    return 1;
}
using var input = Console.OpenStandardInput();
using var heard = File.Create(args[1]);
input.CopyTo(heard);
return 0;
