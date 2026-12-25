import edu.stanford.nlp.ie.crf.CRFClassifier;
import edu.stanford.nlp.ling.CoreAnnotations;
import edu.stanford.nlp.ling.CoreLabel;

import java.io.BufferedReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.security.MessageDigest;
import java.util.ArrayDeque;
import java.util.ArrayList;
import java.util.List;
import java.util.Properties;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

class DyerNER {
    private record Input(String id, Path path) {}
    private record Result(String row, int tokens, int tagged, int spans) {}

    private static Result classify(Input input, String model, int threads) throws Exception {
        String text = Files.readString(input.path(), StandardCharsets.UTF_8);
        text = text.replaceAll("(?U)\\s+", " ").trim();

        Properties settings = new Properties();
        settings.setProperty("inputEncoding", "utf-8");
        settings.setProperty("outputEncoding", "utf-8");
        settings.setProperty("multiThreadClassifier", "1");
        settings.setProperty("outputFormat", "slashTags");

        CRFClassifier<CoreLabel> classifier = new CRFClassifier<>(settings);
        classifier.loadClassifier(model, settings);
        System.err.println("MODELREADY\t" + input.id());

        MessageDigest digest = MessageDigest.getInstance("SHA-256");
        int tokenCount = 0;
        int taggedCount = 0;
        int spanCount = 0;
        for (List<CoreLabel> sentence : classifier.classify(text)) {
            String lastTag = "O";
            boolean inEntity = false;
            for (CoreLabel token : sentence) {
                String word = token.word();
                String tag = token.get(CoreAnnotations.AnswerAnnotation.class);
                if (word == null || tag == null || tag.isEmpty()) {
                    throw new IllegalStateException("Classifier returned an empty token or label");
                }
                if (!tag.equals("O") && !tag.equals("DATE") && !tag.equals("LOCATION") &&
                        !tag.equals("MONEY") && !tag.equals("ORGANIZATION") &&
                        !tag.equals("PERCENT") && !tag.equals("PERSON") && !tag.equals("TIME")) {
                    throw new IllegalStateException("Unexpected classifier label");
                }
                String tagged = word + "/" + tag;
                digest.update(tagged.getBytes(StandardCharsets.UTF_8));
                digest.update((byte) ' ');
                tokenCount++;
                if (!tag.equals("O")) {
                    taggedCount++;
                    if (!inEntity || !tag.equals(lastTag)) spanCount++;
                    inEntity = true;
                } else {
                    inEntity = false;
                }
                lastTag = tag;
            }
        }
        if (tokenCount == 0) throw new IllegalStateException("No tokens classified");
        StringBuilder hex = new StringBuilder();
        for (byte b : digest.digest()) hex.append(String.format("%02x", b));
        System.err.println("CLASSIFIED\t" + input.id() + "\t" + tokenCount + "\t" + taggedCount);
        return new Result(input.id() + "\t" + tokenCount + "\t" + taggedCount + "\t" +
                spanCount + "\t" + hex, tokenCount, taggedCount, spanCount);
    }

    public static void main(String[] args) throws Exception {
        if (args.length != 3) throw new IllegalArgumentException("model manifest workers required");
        String model = args[0];
        Path manifest = Paths.get(args[1]);
        int threads = Integer.parseInt(args[2]);
        if (threads < 1 || threads > 14) throw new IllegalArgumentException("worker bound must be 1..14");

        List<Input> inputs = new ArrayList<>();
        try (BufferedReader reader = Files.newBufferedReader(manifest, StandardCharsets.UTF_8)) {
            String row;
            while ((row = reader.readLine()) != null) {
                String[] fields = row.split("\\t", -1);
                if (fields.length != 2 || fields[0].isEmpty() || fields[1].isEmpty()) {
                    throw new IllegalArgumentException("Malformed private input manifest");
                }
                inputs.add(new Input(fields[0], Paths.get(fields[1])));
            }
        }
        if (inputs.isEmpty()) throw new IllegalArgumentException("Empty private input manifest");

        ExecutorService pool = Executors.newFixedThreadPool(threads);
        ArrayDeque<Future<Result>> pending = new ArrayDeque<>();
        try {
            for (Input input : inputs) {
                pending.add(pool.submit(() -> classify(input, model, threads)));
                if (pending.size() >= threads * 2) {
                    System.out.println(pending.remove().get().row());
                    if (System.out.checkError()) throw new java.io.IOException("Output write failed");
                }
            }
            while (!pending.isEmpty()) {
                System.out.println(pending.remove().get().row());
                if (System.out.checkError()) throw new java.io.IOException("Output write failed");
            }
        } finally {
            pool.shutdownNow();
        }
        System.out.println("DONE\t" + inputs.size());
    }
}
