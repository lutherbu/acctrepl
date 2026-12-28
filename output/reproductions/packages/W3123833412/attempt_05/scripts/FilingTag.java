import edu.stanford.nlp.ie.crf.CRFClassifier;
import edu.stanford.nlp.ling.CoreLabel;
import edu.stanford.nlp.ling.CoreAnnotations;
import java.io.BufferedReader;
import java.io.StringReader;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.Paths;
import java.security.MessageDigest;
import java.util.Properties;
import java.util.List;
import java.util.ArrayDeque;
import java.util.Map;
import java.util.LinkedHashMap;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.Future;

class FilingTag {
  static String sha256(byte[] bytes) throws Exception {
    byte[] digest = MessageDigest.getInstance("SHA-256").digest(bytes);
    StringBuilder out = new StringBuilder(64);
    for (byte value : digest) out.append(String.format("%02x", value & 0xff));
    return out.toString();
  }

  static String section(byte[] bytes, int first, int last) throws Exception {
    StringBuilder out = new StringBuilder();
    int line = 0;
    try (BufferedReader reader = new BufferedReader(
        new StringReader(new String(bytes, StandardCharsets.UTF_8)))) {
      String row;
      while ((row = reader.readLine()) != null) {
        line++;
        if (line > first && line < last) out.append(row).append("\n");
      }
    }
    if (line < last) throw new java.io.IOException("source ended before section boundary");
    return out.toString();
  }

  public static void main(String[] args) throws Exception {
    int cpus = Integer.parseInt(args[2]);
    int expectedDocs = Integer.parseInt(args[3]);
    ExecutorService pool = Executors.newFixedThreadPool(cpus);
    ArrayDeque<Future<String>> ordered = new ArrayDeque<>();
    Properties settings = new Properties();
    settings.setProperty("inputEncoding", "utf-8");
    settings.setProperty("outputEncoding", "utf-8");
    settings.setProperty("multiThreadClassifier", "1");
    int docs = 0;
    try {
      try (BufferedReader reader = Files.newBufferedReader(Paths.get(args[1]), StandardCharsets.UTF_8)) {
        String row;
        while ((row = reader.readLine()) != null) {
          String[] fields = row.split("\\t", -1);
          if (fields.length != 6) throw new java.io.IOException("bad manifest field count");
          final String id = fields[0], expectedSha = fields[5];
          final Path path = Paths.get(fields[1]);
          final int first = Integer.parseInt(fields[2].trim());
          final int last = Integer.parseInt(fields[3].trim());
          final long bytes = Long.parseLong(fields[4].trim());
          if (id.isEmpty() || expectedSha.length() != 64 || !Files.isRegularFile(path)
              || Files.isSymbolicLink(path) || Files.size(path) != bytes) {
            throw new java.io.IOException("source check failed");
          }
          if (first <= 0 || last <= first) throw new java.io.IOException("boundary check failed");
          docs++;
          for (int scope = 1; scope <= 2; scope++) {
            final boolean full = scope == 1;
            final String marker = "ENDDOC" + id + (full ? "_FULL\n" : "_ITEM1A_AVAILABLE\n");
            ordered.add(pool.submit(() -> {
              Properties one = new Properties();
              one.putAll(settings);
              CRFClassifier<CoreLabel> classifier = new CRFClassifier<>(one);
              classifier.loadClassifier(args[0], one);
              System.err.println("MODELREADY");
              byte[] source = Files.readAllBytes(path);
              if (!sha256(source).equals(expectedSha)) throw new java.io.IOException("source digest mismatch");
              String raw = full ? new String(source, StandardCharsets.UTF_8) : section(source, first, last);
              if (!full && raw.isEmpty()) throw new java.io.IOException("empty matched section");
              String normalized = raw.replaceAll("(?U)\\s+", " ").trim();
              Map<String, Map<String, Integer>> frequencies = new LinkedHashMap<>();
              List<List<CoreLabel>> sentences = classifier.classify(normalized);
              for (List<CoreLabel> sentence : sentences) {
                for (CoreLabel token : sentence) {
                  String tag = token.get(CoreAnnotations.AnswerAnnotation.class);
                  if (tag == null || tag.isEmpty()) throw new java.io.IOException("missing tag");
                  String word = token.word();
                  if (word.indexOf("\t") >= 0 || word.indexOf("\n") >= 0 || word.indexOf("\r") >= 0) {
                    throw new java.io.IOException("control in token");
                  }
                  frequencies.computeIfAbsent(word, key -> new LinkedHashMap<>()).merge(tag, 1, Integer::sum);
                }
              }
              StringBuilder output = new StringBuilder();
              for (Map.Entry<String, Map<String, Integer>> word : frequencies.entrySet()) {
                for (Map.Entry<String, Integer> tag : word.getValue().entrySet()) {
                  output.append("FREQ\t").append(word.getKey()).append("\t")
                      .append(tag.getKey()).append("\t").append(tag.getValue()).append("\n");
                }
              }
              return output.append(marker).toString();
            }));
            if (ordered.size() >= cpus * 2) {
              System.out.print(ordered.remove().get());
              if (System.out.checkError()) throw new java.io.IOException("stdout write failed");
            }
          }
        }
      }
      while (!ordered.isEmpty()) {
        System.out.print(ordered.remove().get());
        if (System.out.checkError()) throw new java.io.IOException("stdout write failed");
      }
    } finally {
      pool.shutdownNow();
    }
    if (docs != expectedDocs) throw new java.io.IOException("manifest count mismatch");
    System.out.flush();
    if (System.out.checkError()) throw new java.io.IOException("stdout write failed");
  }
}
