#include <ankerl/unordered_dense.h>

#include <array>
#include <cstddef>
#include <cstdint>
#include <iostream>
#include <limits>
#include <map>
#include <string_view>

namespace {

struct Pet
{
    std::uint16_t index{};
};

constexpr std::size_t operationLimit = 160;

template <typename Map>
bool checkState(const Map& pets, std::size_t size, std::size_t bucketCount, std::string_view phase)
{
    if (pets.size() != size)
    {
        std::cerr << phase << " size mismatch: expected " << size
                  << ", got " << pets.size() << std::endl;
        return false;
    }

    if constexpr (requires { pets.bucket_count(); })
    {
        if (pets.bucket_count() != bucketCount)
        {
            std::cerr << phase << " bucket mismatch: expected " << bucketCount
                      << ", got " << pets.bucket_count() << std::endl;
            return false;
        }
    }
    return true;
}

template <typename Map>
int replay()
{
    Map pets;
    std::array<Pet, operationLimit> petStorage{};
    std::size_t operations = 0;
    char mutation{};
    unsigned int rawIndex{};
    std::size_t previousSize{};
    std::size_t previousBuckets{};
    int completed{};
    std::size_t nextSize{};
    std::size_t nextBuckets{};

    bool incompleteObserved = false;
    while (std::cin >> mutation)
    {
        if (!(std::cin >> rawIndex >> previousSize >> previousBuckets
                       >> completed >> nextSize >> nextBuckets) ||
            operations == operationLimit || incompleteObserved ||
            rawIndex > std::numeric_limits<std::uint16_t>::max() ||
            (mutation != 'I' && mutation != 'E') || (completed != 0 && completed != 1))
        {
            std::cerr << "Invalid replay event" << std::endl;
            return 2;
        }

        const auto index = static_cast<std::uint16_t>(rawIndex);
        if (!checkState(pets, previousSize, previousBuckets, "before"))
        {
            return 3;
        }

        std::cout << operations + 1 << " begin " << mutation << " " << index << std::endl;
        if (mutation == 'I')
        {
            petStorage[operations].index = index;
            pets[index] = &petStorage[operations];
        }
        else
        {
            const auto found = pets.find(index);
            if (found == pets.end())
            {
                std::cerr << "Missing erase index " << index << std::endl;
                return 4;
            }
            pets.erase(found);
        }
        std::cout << operations + 1 << " end " << mutation << " " << index << std::endl;
        ++operations;

        if (completed == 0)
        {
            incompleteObserved = true;
            std::cout << "Last observed incomplete operation returned in replay" << std::endl;
        }
        else if (!checkState(pets, nextSize, nextBuckets, "after"))
        {
            return 5;
        }
    }

    if (!std::cin.eof() || operations == 0)
    {
        std::cerr << "Missing or invalid replay stream" << std::endl;
        return 6;
    }

    std::cout << "Completed " << operations << " ordinary map operations" << std::endl;
    return 0;
}

} // namespace

int main(int argc, char** argv)
{
    if (argc == 2 && std::string_view(argv[1]) == "--std-map")
    {
        return replay<std::map<std::uint16_t, Pet*>>();
    }
    if (argc != 1)
    {
        return 2;
    }

    return replay<ankerl::unordered_dense::map<std::uint16_t, Pet*>>();
}
